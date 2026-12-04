import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../data/app_controller.dart';
import '../data/jlu_parser.dart';
import '../data/academic_fetch.dart';
import '../data/academic_snapshot.dart';
import '../models/models.dart';
import '../models/credit_plan.dart';
import '../services/app_update_service.dart';
import '../services/jlu_login_route.dart';
import '../services/session_store.dart';
import '../theme/app_theme.dart';

/// 账户 / 数据同步页：内嵌 WebView 登录吉大教务，并获取真实数据。
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.controller,
    this.forceLogin = false,
  });

  final AppController controller;
  final bool forceLogin;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // webvpn 根地址：未登录时显示「网页版VPN系统」登录界面。
  static const _portal = 'https://vpn.jlu.edu.cn/';
  bool _directLogin = false;
  String get _entryUrl => _directLogin ? 'https://iedu.jlu.edu.cn/' : _portal;
  final List<String> _navigationTrace = [];

  void _tracePage(String event, String url) {
    final uri = Uri.tryParse(url);
    final origin = uri != null && uri.hasAuthority
        ? '${uri.scheme}://${uri.host}'
        : '未知站点';
    final kind =
        RegExp(
          r'cas|tpass|authserver|login',
          caseSensitive: false,
        ).hasMatch('${uri?.host} ${uri?.path}')
        ? '认证页'
        : JluLoginRoute.fromUrl(url) != null
        ? '教务页'
        : '导航或其他页';
    _trace('$event：$origin · $kind');
  }

  void _trace(String event) {
    if (_navigationTrace.isNotEmpty && _navigationTrace.last == event) return;
    _navigationTrace.add(event);
    if (_navigationTrace.length > 20) _navigationTrace.removeAt(0);
  }

  WebViewController? _webController;
  WebViewController get _controller => _webController!;
  WebViewCookieManager? _cookieManager;
  bool _initializing = false;
  int _attempt = 0;
  int _page = 0;
  Timer? _pageTimeout;
  Timer? _blankCheck;
  String _stage = '准备登录';
  String? _loginError;
  bool _loading = true;
  double _progress = 0;
  String _currentUrl = _portal;

  // WebView 内取数状态机
  bool _realFetching = false;
  bool _loginVisible = true; // true=显示登录页；false=白色静默页
  int _fetchPhase = 0;
  String _base = '';
  String _vpnSuffix = '?vpn-12-o2-iedu.jlu.edu.cn';
  AcademicSnapshot? _snapshot;
  String _semester = '';
  Semester? _currentSemObj;
  List<Semester> _realSemesters = [];
  List<Grade> _realGrades = [];
  DateTime? _gradesReadAt;
  String? _gradeOwner;

  final bool _webReady =
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android);

  @override
  void initState() {
    super.initState();
    if (_webReady) {
      unawaited(_startLogin());
    } else {
      _loading = false;
      _loginError = '此设备暂不支持应用内登录';
    }
  }

  Future<WebViewController> _createWebView(int attempt) async {
    final controller = WebViewController();
    await controller.setOverScrollMode(WebViewOverScrollMode.never);
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(const Color(0xFFFFFFFF));
    await controller.setUserAgent(
      'Mozilla/5.0 (Linux; Android 12; Pixel 5) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
    );
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onProgress: (p) {
          if (!mounted || attempt != _attempt) return;
          setState(() => _progress = p / 100.0);
        },
        onPageStarted: (u) {
          if (!mounted || attempt != _attempt) return;
          _tracePage('开始加载', u);
          _page++;
          _blankCheck?.cancel();
          setState(() {
            _currentUrl = u;
            _loading = true;
            _stage = _realFetching ? '同步教务数据' : '加载登录网页';
            _loginError = null;
          });
          _watchPage();
        },
        onPageFinished: (u) {
          if (!mounted || attempt != _attempt || _loginError != null) return;
          _tracePage('加载完成', u);
          _pageTimeout?.cancel();
          setState(() {
            _currentUrl = u;
            _loading = false;
            _stage = _realFetching ? '同步教务数据' : '登录网页已加载';
          });
          _detectLogin();
          _injectLoginHelper();
          if (_realFetching) {
            _watchPage();
            _injectRealFetch();
          }
          if (!_realFetching) {
            final page = _page;
            _blankCheck?.cancel();
            _blankCheck = Timer(const Duration(seconds: 8), () {
              unawaited(_checkBlankPage(attempt, page));
            });
          }
          // VPN navigation is not education authentication. Probe only after
          // reaching an education-system URL; keep the school page visible.
          if (!_realFetching &&
              _loginVisible &&
              JluLoginRoute.fromUrl(u) != null) {
            _useRealData();
          }
        },
        onWebResourceError: (error) {
          if (!mounted ||
              attempt != _attempt ||
              error.isForMainFrame == false) {
            return;
          }
          // Only expose standard error names, never raw URLs or login tokens.
          final name = RegExp(r'ERR_[A-Z_]+')
              .firstMatch(error.description)
              ?.group(0);
          _showLoginError(
            '网页加载失败：${name ?? error.errorType?.name ?? 'unknown'}（${error.errorCode}）',
          );
        },
        onHttpError: (error) {
          if (!mounted || attempt != _attempt) return;
          final mainUrl = Uri.tryParse(_currentUrl)
              ?.replace(fragment: '')
              .toString();
          if (error.request?.uri.replace(fragment: '').toString() == mainUrl) {
            _showLoginError(
              '网页返回 HTTP ${error.response?.statusCode ?? '未知错误'}',
            );
          }
        },
        onSslAuthError: (error) {
          unawaited(error.cancel());
          if (!mounted || attempt != _attempt) return;
          const reasons = {
            'The date of the certificate is invalid.': 'CERT_DATE_INVALID',
            'The certificate has expired.': 'CERT_EXPIRED',
            'Hostname mismatch.': 'CERT_HOST_MISMATCH',
            'The certificate is not yet valid.': 'CERT_NOT_YET_VALID',
            'The certificate authority is not trusted.':
                'CERT_AUTHORITY_UNTRUSTED',
          };
          final reason =
              reasons[error.platform.description] ?? 'CERTIFICATE_ERROR';
          _trace('证书校验：$reason');
          _showLoginError('网页证书校验失败：$reason');
        },
        onUrlChange: (change) {
          if (!mounted || attempt != _attempt || change.url == null) return;
          setState(() => _currentUrl = change.url!);
        },
      ),
    );
    await controller.addJavaScriptChannel(
      'JluBridge',
      onMessageReceived: (message) {
        if (mounted && attempt == _attempt && _loginError == null) {
          _handleBridge(message);
        }
      },
    );
    return controller;
  }

  Future<void> _startLogin() async {
    if (_initializing || !_webReady) return;
    _initializing = true;
    final oldController = _webController;
    final attempt = ++_attempt;
    _page++;
    _pageTimeout?.cancel();
    _blankCheck?.cancel();
    setState(() {
      _loading = true;
      _progress = 0;
      _loginError = null;
      _loginVisible = true;
      _realFetching = false;
      _navigationTrace.clear();
      _trace('入口：${_directLogin ? '教务直连' : 'WebVPN'}');
      _currentUrl = _entryUrl;
      _stage = '初始化内嵌浏览器';
      _webController = null;
    });
    try {
      if (oldController != null) {
        try {
          await oldController
              .loadHtmlString('')
              .timeout(const Duration(seconds: 3));
        } catch (_) {
          // Retired callbacks are ignored; a failed stop must not block retry.
        }
      }
      _cookieManager ??= WebViewCookieManager();
      final controller = await _createWebView(attempt)
          .timeout(const Duration(seconds: 10));
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _webController = controller;
        _stage = '清理登录会话';
      });
      await _cookieManager!.clearCookies().timeout(const Duration(seconds: 10));
      if (!mounted || attempt != _attempt) return;
      if (!widget.forceLogin) {
        setState(() => _stage = '恢复登录会话');
        await _restoreSession().timeout(const Duration(seconds: 10));
      }
      if (!mounted || attempt != _attempt) return;
      setState(() => _stage = '请求登录入口');
      _watchPage();
      await controller
          .loadRequest(Uri.parse(_entryUrl))
          .timeout(const Duration(seconds: 10));
    } catch (error) {
      if (!mounted || attempt != _attempt) return;
      _showLoginError(
        error is TimeoutException
            ? '$_stage超时'
            : '$_stage失败（${error.runtimeType}）',
      );
    } finally {
      _initializing = false;
      if (mounted) setState(() {});
    }
  }

  void _watchPage() {
    _pageTimeout?.cancel();
    _pageTimeout = Timer(const Duration(seconds: 30), () {
      _showLoginError('网页加载超过 30 秒，尚未完成');
    });
  }

  void _showLoginError(String message) {
    if (!mounted) return;
    _pageTimeout?.cancel();
    _blankCheck?.cancel();
    setState(() {
      _loginError = message;
      _loading = false;
      _realFetching = false;
      _loginVisible = true;
    });
  }

  Future<void> _checkBlankPage(int attempt, int page) async {
    if (!mounted ||
        attempt != _attempt ||
        page != _page ||
        _realFetching ||
        _loginError != null) {
      return;
    }
    try {
      // Inspect visible structure only; no page text, form values or cookies are collected.
      var result = await _controller
          .runJavaScriptReturningResult(r'''
        (function() {
          var body = document.body;
          var textLength = body ? (body.innerText || '').trim().length : 0;
          var elements = document.querySelectorAll('input,button,img,iframe,canvas,svg');
          var visible = 0;
          for (var i = 0; i < elements.length; i++) {
            var rect = elements[i].getBoundingClientRect();
            var style = getComputedStyle(elements[i]);
            if (rect.width > 0 && rect.height > 0 && style.visibility !== 'hidden' && style.display !== 'none' && style.opacity !== '0') visible++;
          }
          return JSON.stringify({textLength:textLength, visible:visible});
        })();
      ''')
          .timeout(const Duration(seconds: 5));
      if (!mounted ||
          attempt != _attempt ||
          page != _page ||
          _realFetching ||
          _loginError != null) {
        return;
      }
      for (var i = 0; i < 2 && result is String; i++) {
        result = jsonDecode(result);
      }
      final data = result as Map;
      if (data['textLength'] == 0 && data['visible'] == 0) {
        _showLoginError('网页已加载，但未检测到页面内容：EMPTY_PAGE');
      }
    } catch (_) {
      if (mounted &&
          attempt == _attempt &&
          page == _page &&
          !_realFetching &&
          _loginError == null) {
        _showLoginError('无法确认登录网页是否正常显示：PAGE_CHECK_FAILED');
      }
    }
  }

  Future<void> _runScript(String script) async {
    final attempt = _attempt;
    final page = _page;
    try {
      await _controller
          .runJavaScript(script)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      if (mounted &&
          attempt == _attempt &&
          page == _page &&
          _loginError == null) {
        _showLoginError('登录网页脚本执行失败：SCRIPT_ERROR');
      }
    }
  }

  @override
  void dispose() {
    _attempt++;
    _pageTimeout?.cancel();
    _blankCheck?.cancel();
    super.dispose();
  }

  /// VPN login only advances navigation; it never starts education-data fetches.
  void _detectLogin() {
    if (!_webReady) return;
    const js = r'''
    (function(){
      if (window.__jluLoginDetect) return;
      window.__jluLoginDetect = true;
      function signal(){ try{ window.JluBridge.postMessage(JSON.stringify({t:'vpnLoggedIn'})); }catch(e){} }
      function check(u, status, text){
        if (/\/user\/info(\?|$)/.test(u) && status === 200) {
          try { var j = JSON.parse(text); if (j && j.username) signal(); } catch(e){}
        }
      }
      var ofetch = window.fetch;
      if (ofetch){
        window.fetch = function(){
          var a = arguments;
          var u = (typeof a[0]==='string') ? a[0] : String(a[0]);
          return ofetch.apply(this,a).then(function(res){
            if (/\/user\/info(\?|$)/.test(u) && res.status===200){
              res.clone().text().then(function(t){ check(u, res.status, t); });
            }
            return res;
          });
        };
      }
      var XHR = window.XMLHttpRequest;
      if (XHR){
        var open = XHR.prototype.open;
        XHR.prototype.open = function(m,u){ this.__ju=(typeof u==='string')?u:String(u); return open.apply(this,arguments); };
        var send = XHR.prototype.send;
        XHR.prototype.send = function(){
          var self=this;
          this.addEventListener('loadend', function(){
            if (/\/user\/info(\?|$)/.test(self.__ju||'') && self.status===200){
              try { var j=JSON.parse(self.responseText||''); if (j && j.username) signal(); } catch(e){}
            }
          });
          return send.apply(this,arguments);
        };
      }
    })();
    ''';
    unawaited(_runScript(js));
  }

  // ------------------------------ 取数 ------------------------------
  Future<void> _useRealData() async {
    if (!_webReady ||
        _webController == null ||
        _initializing ||
        _loginError != null) {
      return;
    }
    if (_realFetching) return;
    final route = JluLoginRoute.fromUrl(_currentUrl);
    if (route == null) {
      setState(() {
        _loginVisible = true;
        _stage = '请先从导航页进入教务系统';
      });
      _injectLoginHelper();
      return;
    }
    _base = route.base;
    _vpnSuffix = route.suffix;
    _realFetching = true;
    _blankCheck?.cancel();
    setState(
      () => _stage = route.viaVpn ? '验证教务认证（WebVPN 代理）' : '验证教务认证（校园网直连）',
    );
    _fetchPhase = 0;
    _semester = '';
    _currentSemObj = null;
    _realSemesters = [];
    _realGrades = [];
    _goModule('cjcx', 'cjcx');
  }

  void _goModule(String module, String route) {
    final url =
        '$_base/jwapp/sys/$module/*default/index.do?THEME=purple&EMAP_LANG=zh#/$route';
    unawaited(_loadPage(Uri.parse(url)));
  }

  Future<void> _loadPage(Uri url) async {
    final attempt = _attempt;
    try {
      _watchPage();
      await _controller.loadRequest(url).timeout(const Duration(seconds: 10));
    } catch (error) {
      if (mounted && attempt == _attempt) {
        _showLoginError('请求教务页面失败（${error.runtimeType}）');
      }
    }
  }

  void _injectRealFetch() {
    // Authentication redirects must remain visible so the user can finish login.
    if (JluLoginRoute.fromUrl(_currentUrl) == null) {
      _waitForEducationLogin();
      return;
    }
    final js = academicFetchScript(
      base: _base,
      vpnSuffix: _vpnSuffix,
      phase: _fetchPhase,
      semesters: _realSemesters.map((s) => s.id),
      refresh: false,
    );
    unawaited(_runScript(js));
  }

  void _waitForEducationLogin() {
    _pageTimeout?.cancel();
    setState(() {
      _realFetching = false;
      _loginVisible = true;
      _stage = '请完成教务系统认证，再点击确认登录';
    });
  }

  void _handleJluData(Map<String, dynamic> data) {
    if (!_realFetching) return;
    final phase = (data['phase'] as num?)?.toInt() ?? -1;
    if (phase != _fetchPhase) return;
    if (data['err'] != null) {
      final raw = data['err'].toString();
      final code =
          RegExp(r'ERR_[A-Z_]+').firstMatch(raw)?.group(0) ??
          (raw.contains('Failed to fetch') ? 'FETCH_FAILED' : 'FETCH_ERROR');
      _showLoginError('教务数据请求失败：$code（阶段 $phase）');
      return;
    }
    try {
      if (phase == 0) {
        if ((data['status'] as num?)?.toInt() != 200) {
          _failWithStatus(data, '成绩');
          return;
        }
        final responseText = (data['txt'] as String?) ?? '';
        if (responseText.trimLeft().startsWith('<')) {
          _showLoginError('教务接口返回网页而非数据：HTML_RESPONSE（可能尚未完成教务认证）');
          return;
        }
        final json = jsonDecode(responseText);
        if (json is! Map ||
            json['datas'] is! Map ||
            json['datas']['xscjcx'] is! Map ||
            json['datas']['xscjcx']['rows'] is! List) {
          _showLoginError('教务认证尚未确认：INVALID_DATA_RESPONSE');
          return;
        }
        setState(() {
          _loginVisible = false;
          _stage = '教务认证完成，正在同步数据';
        });
        _realGrades = JluParser.grades(responseText);
        _gradeOwner = JluParser.recordOwner(
          responseText,
          'xscjcx',
          pageOwner: data['pageOwner'] as String?,
        );
        _gradesReadAt = DateTime.now();
        final map = <String, Semester>{
          if (widget.controller.ownsAcademicData(
            CreditPlan.accountKey(_gradeOwner),
          ))
            for (final t in widget.controller.semesters) t.id: t,
        };
        for (final g in _realGrades) {
          if (g.semesterId.isNotEmpty) {
            map[g.semesterId] = Semester(g.semesterId, g.semesterLabel);
          }
        }
        _realSemesters = map.values.toList()
          ..sort((a, b) => b.id.compareTo(a.id));
        _fetchPhase = 1;
        _goModule('wdkb', 'xskcb');
      } else if (phase == 1) {
        final curList = JluParser.semesters((data['semTxt'] as String?) ?? '');
        if (curList.isNotEmpty) _currentSemObj = curList.first;
        _semester =
            _currentSemObj?.id ??
            (_realSemesters.isNotEmpty ? _realSemesters.first.id : '');
        if (_currentSemObj != null &&
            !_realSemesters.any((s) => s.id == _currentSemObj!.id)) {
          _realSemesters.insert(0, _currentSemObj!);
        }
        _snapshot = AcademicSnapshot(data);
        _fetchPhase = 2;
        _goModule('studentWdksapApp', 'wdksap');
      } else if (phase == 2) {
        _realFetching = false;
        _pageTimeout?.cancel();
        _blankCheck?.cancel();
        if (_realSemesters.isEmpty) {
          _showLoginError('教务未返回可用学期：NO_SEMESTER');
          return;
        }
        final current = _realSemesters.firstWhere(
          (s) => s.id == _semester,
          orElse: () => _realSemesters.first,
        );
        final missing = _snapshot!.apply(
          widget.controller,
          _realGrades,
          _realSemesters,
          current,
          data,
          sameSession: false,
          gradesReadAt: _gradesReadAt,
          gradeOwner: _gradeOwner,
        );
        if (missing.isNotEmpty) _notify('已登录，${missing.join('、')}暂未更新');
        _persistSession();
        if (Navigator.canPop(context)) {
          Navigator.of(context).pop(true);
        } else {
          widget.controller.selectTab(1);
        }
      }
    } catch (e) {
      _showLoginError('教务数据解析失败（${e.runtimeType}）');
    }
  }

  void _failWithStatus(Map<String, dynamic> data, String what) {
    final status = data['status'] ?? '?';
    _showLoginError('$what取数失败：HTTP $status');
  }

  void _notify(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ------------------------------ 会话 ------------------------------
  Future<void> _persistSession() async {
    try {
      final route = JluLoginRoute.fromUrl('$_base/jwapp/');
      if (route == null) return;
      final cookies = <WebViewCookie>[];
      for (final host in [
        'vpn.jlu.edu.cn',
        'iedu.jlu.edu.cn',
        'cas.jlu.edu.cn',
      ]) {
        cookies.addAll(
          await _cookieManager!.getCookies(domain: Uri.https(host)),
        );
      }
      if (cookies.isEmpty) return;
      final list = cookies
          .map(
            (c) => {
              'name': c.name,
              'value': c.value,
              'domain': c.domain,
              'path': c.path,
            },
          )
          .toList();
      await SessionStore.writeCookies(jsonEncode(list));
      await SessionStore.writeLoginRoute(route);
    } catch (_) {}
  }

  Future<void> _restoreSession() async {
    try {
      final raw = await SessionStore.readCookies();
      if (raw == null) return;
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      for (final c in list) {
        await _cookieManager!.setCookie(
          WebViewCookie(
            name: (c['name'] as String?) ?? '',
            value: (c['value'] as String?) ?? '',
            domain: (c['domain'] as String?) ?? 'vpn.jlu.edu.cn',
            path: (c['path'] as String?) ?? '/',
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _logout() async {
    _realFetching = false;
    await widget.controller.logout();
    if (!mounted) return;
    if (_webReady) {
      await _startLogin();
    }
    _notify('已退出登录（下次需重新登录）');
  }

  void _injectLoginHelper() {
    if (!_webReady) return;
    const js = r'''
    (function(){
      try {
        // 只处理吉大域名（vpn/nic/cas 等），先套上移动端 viewport，
        // 否则整页按桌面排版渲染会缩到屏幕外、看起来是白屏。
        if (!/(^|\.)jlu\.edu\.cn$/.test(location.host)) return;
        var v = document.querySelector('meta[name=viewport]');
        if (!v){ v = document.createElement('meta'); v.name='viewport'; document.head.appendChild(v); }
        v.setAttribute('content','width=device-width, initial-scale=1, maximum-scale=5, user-scalable=yes');
        document.documentElement.style.overflow='auto';
        document.body.style.overflow='auto';
        function reportAuthentication(){
          var txt=document.body.innerText||'';
          if (/拒绝通过\s*WEBVPN\s*访问/i.test(txt)) {
            window.JluBridge.postMessage(JSON.stringify({t:'vpnAccessBlocked'}));
            return;
          }
          if (/扫码登录|密码登录|手机登录/.test(txt)) {
            window.JluBridge.postMessage(JSON.stringify({t:'authenticationPage'}));
          }
        }
        reportAuthentication();
        if (!window.__jluAuthObserver) {
          window.__jluAuthObserver=true;
          var authChecks=0;
          var authTimer=setInterval(function(){
            reportAuthentication();
            if (++authChecks >= 30) clearInterval(authTimer);
          }, 2000);
        }
        if (/\/https\//.test(location.pathname)) return; // 不要动代理后的 iedu 页面
        // 登录/导航页自动点击：校外 webvpn 登录页、校园网 nic 导航页、CAS 认证页都处理
        if (!/(vpn|nic|cas)\.jlu\.edu\.cn/.test(location.host)) return;
        if (window.__jluLoginHelper) return;
        window.__jluLoginHelper = true;
        // 页面内容是异步填充的，用定时器持续轮询：
        //  登录页 -> 点“密码登录”；导航页 -> 滚动并点“融合门户/iedu”。
        var tries=0;
        var fin=0;
        // 在顶层文档及同源 iframe 中查找目标链接
        function findAnchor(re){
          function scan(doc){
            try{
              var as=doc.querySelectorAll('a');
              for (var j=0;j<as.length;j++){
                var h=as[j].getAttribute('href')||'';
                var txt=(as[j].textContent||'').trim();
                if (re.test(txt)||re.test(h)) return as[j];
              }
            }catch(e){}
            try{
              var ifs=doc.querySelectorAll('iframe');
              for (var k=0;k<ifs.length;k++){
                try{ var r=scan(ifs[k].contentDocument); if(r) return r; }catch(e){}
              }
            }catch(e){}
            return null;
          }
          return scan(document);
        }
        var timer=setInterval(function(){
          if (++tries>200){ window.__jluLoginHelper=false; fin=1; clearInterval(timer); return; } // ~60s 上限
          var bodyText = document.body.innerText || '';
          if (/密码登录|获取验证码|请登录/.test(bodyText)) {
            return; // 认证方式由用户选择，不干预扫码或密码登录。
          }
          // Prefer an actual education host over a generic portal label.
          // "融合门户" alone can refer to an unrelated school service.
          var a = findAnchor(/iedu\.jlu\.edu\.cn/i) ||
                  findAnchor(/教务管理|教务系统|本科生教务/i);
          if (a){
            // VPN links often target a new window; keep authentication in this WebView.
            a.target='_self';
            var href=a.href||'';
            if (/^https?:\/\//i.test(href)) window.location.assign(href);
            else a.click();
            fin=1; clearInterval(timer); return;
          }
          // 查找失败则尝试在顶层与 iframe 内滚动
          function scrollAll(doc){
            try{ doc.defaultView.scrollBy(0,200); }catch(e){}
            try{
              var ifs=doc.querySelectorAll('iframe');
              for (var k=0;k<ifs.length;k++){ try{ scrollAll(ifs[k].contentDocument); }catch(e){} }
            }catch(e){}
          }
          if (/vpn 导航|校内vpn导航|融合门户/i.test(bodyText)) {
            scrollAll(document);
          }
        }, 300);
      } catch(e){}
    })();
    ''';
    unawaited(_runScript(js));
  }

  void _handleBridge(JavaScriptMessage msg) {
    try {
      final data = jsonDecode(msg.message) as Map<String, dynamic>;
      if (data['t'] == 'vpnAccessBlocked' && !_realFetching) {
        setState(() {
          _stage = '学校网页限制 WebVPN 访问，请切换教务直连';
          _trace('网页状态：学校限制 WebVPN 访问');
        });
        return;
      }
      if (data['t'] == 'authenticationPage' && !_realFetching) {
        setState(() {
          _stage = '当前仍为认证页，扫码后请等待网页跳转';
          _trace('网页状态：仍显示认证入口');
        });
        return;
      }
      if (data['t'] == 'vpnLoggedIn') {
        _trace('WebVPN 会话已建立');
        if (!_realFetching) {
          setState(() {
            _loginVisible = true;
            _stage = 'VPN 已登录，请进入教务系统';
          });
          _injectLoginHelper();
        }
        return;
      }
      if (data['t'] == 'educationLoginRequired') {
        _waitForEducationLogin();
        return;
      }
      if (data['t'] == 'jluData') {
        _handleJluData(data);
      }
    } catch (_) {}
  }

  // ------------------------------ UI ------------------------------
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final hasData = widget.controller.hasRealData;
        final showLogin =
            _loginError != null ||
            (_loginVisible && (widget.forceLogin || !hasData));
        return SafeArea(
          child: Column(
            children: [
              if (showLogin) _loginEntrySelector(),
              showLogin ? const SizedBox.shrink() : _accountHeader(hasData),
              Expanded(
                child: Stack(
                  children: [
                    if (_webController != null)
                      WebViewWidget(controller: _controller),
                    if (_loading)
                      Align(
                        alignment: Alignment.topCenter,
                        child: LinearProgressIndicator(
                          value: _progress > 0 ? _progress : null,
                        ),
                      ),
                    if (!showLogin)
                      Positioned.fill(child: _whiteOverlay(hasData)),
                    if (_loginError != null)
                      Positioned.fill(child: _loginFailure()),
                  ],
                ),
              ),
              if (showLogin && _loginError == null) _loginStatus(),
              _actions(hasData, showLogin),
            ],
          ),
        );
      },
    );
  }

  String get _diagnosticText {
    final uri = Uri.tryParse(_currentUrl);
    // Origin only: CAS/VPN query strings and paths may contain session tokens.
    final origin = uri != null && uri.hasAuthority
        ? '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}'
        : '尚未打开网页';
    return 'JLUCloud ${AppUpdateService.currentVersionName}\n阶段：$_stage\n站点：$origin\n进度：${(_progress * 100).round()}%\n结果：${_loginError ?? '等待登录'}\n最近跳转：\n${_navigationTrace.join('\n')}';
  }

  Widget _loginEntrySelector() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('教务直连')),
              ButtonSegment(value: false, label: Text('WebVPN')),
            ],
            selected: {_directLogin},
            onSelectionChanged: _initializing || _realFetching
                ? null
                : (values) {
                    if (values.single == _directLogin) return;
                    setState(() => _directLogin = values.single);
                    unawaited(_startLogin());
                  },
          ),
        ),
        IconButton(
          tooltip: '登录诊断',
          icon: const Icon(Icons.info_outline),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('登录诊断'),
              content: SingleChildScrollView(
                child: SelectableText(_diagnosticText),
              ),
              actions: [
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _diagnosticText),
                    );
                    if (context.mounted) Navigator.pop(context);
                    _notify('诊断信息已复制');
                  },
                  child: const Text('复制'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('关闭'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _loginFailure() {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.error_outline, size: 42, color: scheme.error),
                const SizedBox(height: 14),
                const Text(
                  '登录页面未能正常打开',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 18),
                SelectableText(
                  _diagnosticText,
                  style: const TextStyle(height: 1.6),
                ),
                const SizedBox(height: 12),
                const Text('请复制下面的诊断信息反馈。重新尝试不会删除本地课表和成绩。'),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _webReady && !_initializing ? _startLogin : null,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重新尝试'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _diagnosticText),
                    );
                    _notify('诊断信息已复制');
                  },
                  icon: const Icon(Icons.copy_outlined),
                  label: const Text('复制诊断信息'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _loginStatus() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _loading ? '$_stage…' : _stage,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          if (JluLoginRoute.fromUrl(_currentUrl) != null && !_realFetching)
            TextButton(
              onPressed: _initializing ? null : _useRealData,
              child: const Text('确认登录'),
            ),
          TextButton(
            onPressed: _initializing ? null : _startLogin,
            child: const Text('重新加载'),
          ),
        ],
      ),
    );
  }

  Widget _accountHeader(bool hasData) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          const Text(
            '账户',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const Spacer(),
          if (_realFetching)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
    );
  }

  Widget _whiteOverlay(bool hasData) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surface,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_realFetching) ...[
              const CircularProgressIndicator(strokeWidth: 3),
              const SizedBox(height: 16),
              const Text('正在登录…', style: TextStyle(fontSize: 14)),
              const SizedBox(height: 6),
              Text(
                '首次登录需要一点时间，请稍候',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ] else ...[
              Icon(
                hasData ? Icons.cloud_done_outlined : Icons.lock_outline,
                size: 48,
                color: hasData ? AppTheme.pass : scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                hasData ? '数据已同步到本机' : '尚未登录',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hasData ? '点下方「刷新真实数据」可更新' : '请先登录',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _actions(bool hasData, bool showLogin) {
    if (showLogin) return const SizedBox.shrink();
    if (hasData) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _webReady && _webController != null && !_initializing
                    ? _useRealData
                    : null,
                icon: const Icon(Icons.sync),
                label: const Text('刷新数据'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _logout,
                icon: const Icon(Icons.logout),
                label: const Text('退出账号'),
              ),
            ),
          ],
        ),
      );
    }
    // 登录状态不显示按钮：登录成功后自动检测、自动取数。
    return const SizedBox.shrink();
  }
}
