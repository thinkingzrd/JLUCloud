// Read the same authenticated module pages for both login and manual refresh.
import 'dart:convert';

String academicFetchScript({
  required String base,
  required String vpnSuffix,
  required int phase,
  required Iterable<String> semesters,
  required bool refresh,
  int run = 0,
}) {
  final prefix =
      '''
    const BASE = ${jsonEncode(base)};
    var SUF='${vpnSuffix.isEmpty ? '' : '?vpn-12-o2-iedu.jlu.edu.cn'}';
    const phase = $phase, run = $run, terms = ${jsonEncode(semesters.toList())};
    const channel = '${refresh ? 'sync' : 'jluData'}';
  ''';
  return '(async function(){' +
      prefix +
      r'''
    const pageOwner = typeof window.userId === 'string' ? window.userId.trim() : null;
    function post(fields) {
      window.JluBridge.postMessage(JSON.stringify({t:channel,phase,run,pageOwner,...fields}));
    }
    function expired() {
      post({t:channel==='sync'?'expired':'educationLoginRequired'});
      throw Error('SESSION_EXPIRED');
    }
    async function read(path, form={}) {
      const response = await fetch(BASE+'/jwapp/sys/'+path+SUF, {
        method:'POST', credentials:'include', cache:'no-store',
        headers:{'X-Requested-With':'XMLHttpRequest'}, body:new URLSearchParams(form),
        signal:AbortSignal.timeout(25000)
      });
      const text=await response.text();
      if(response.status===401 || /\/(login|signin)(?:[/?#]|$)/i.test(response.url) ||
         (text.trimStart().startsWith('<') && /统一身份认证|密码登录|type\s*=\s*["']password/i.test(text))) expired();
      if(!response.ok) throw Error('HTTP_'+response.status);
      const json=JSON.parse(text);
      const key=path.split('/').pop().split('.')[0];
      if((json.code!=null && String(json.code)!=='0') || !Array.isArray(json.datas?.[key]?.rows)) throw Error('INVALID_'+key);
      return json.datas[key];
    }
    const pack=(key,rows)=>JSON.stringify({datas:{[key]:{rows}}});
    async function fetchTerms(path,key,makeForm) {
      const out={};
      await Promise.all(terms.map(async term=>{
        try { const node=await read(path,makeForm(term));out[term]={s:200,t:pack(key,node.rows)}; }
        catch(e){if(e.message==='SESSION_EXPIRED')throw e;out[term]={s:0};}
      }));
      return out;
    }
    async function optional(path,form) {
      try {const node=await read(path,form);return pack(path.split('/').pop().split('.')[0],node.rows);}
      catch(e){if(e.message==='SESSION_EXPIRED')throw e;return null;}
    }
    try {
      if(document.querySelector('input[type="password"]')) expired();
      if(phase===0) {
        const rows=[], seen=new Set();
        for(let page=1;;page++) {
          const node=await read('cjcx/modules/cjcx/xscjcx.do',{pageNumber:page,pageSize:100});
          const signature=JSON.stringify(node.rows);
          if(seen.has(signature))throw Error('REPEATED_GRADE_PAGE');
          seen.add(signature);rows.push(...node.rows);
          const total=Number(node.totalSize??-1);
          if(total>=0 ? rows.length>=total : node.rows.length<100)break;
          if(!node.rows.length)throw Error('INCOMPLETE_GRADES');
        }
        post({status:200,txt:pack('xscjcx',rows)});
      } else if(phase===1) {
        const base='wdkb/modules/';
        const sem=await read(base+'jshkcb/dqxnxq.do');
        const current=sem.rows[0]?.DM||sem.rows[0]?.XNXQDM;
        if(!current)throw Error('NO_SEMESTER');
        if(!terms.includes(current))terms.unshift(current);
        const [startYear,endYear,termNo]=current.split('-');
        const today=new Date();
        const date=[today.getFullYear(),today.getMonth()+1,today.getDate()].join('-');
        const [jcTxt,zcTxt,stTxt,schMap]=await Promise.all([
          optional(base+'jshkcb/jc.do'),
          optional(base+'jshkcb/dqzc.do',{XN:startYear+'-'+endYear,XQ:termNo,RQ:date}),
          optional(base+'xskcb/cxxsjbxx.do'),
          fetchTerms(base+'xskcb/cxxszhxqkb.do','cxxszhxqkb',sid=>({XNXQDM:sid}))
        ]);
        post({semTxt:pack('dqxnxq',sem.rows),jcTxt,zcTxt,stTxt,schMap});
      } else {
        const exMap=await fetchTerms('studentWdksapApp/WdksapController/cxxsksap.do','cxxsksap',
          sid=>({requestParamStr:JSON.stringify({XNXQDM:sid,'*order':'-KSRQ,-KSSJMS'})}));
        post({exMap});
      }
    } catch(e) {if(e.message!=='SESSION_EXPIRED')post({err:String(e)});}
  })();''';
}
