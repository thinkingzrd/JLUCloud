import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/credit_plan.dart';
import '../models/models.dart';
import 'login_screen.dart';
import 'academic_refresh.dart';
import '../data/app_controller.dart';
import '../widgets/credit_plan_card.dart';

import '../services/jlu_login_route.dart';
import '../services/session_store.dart';

class CreditPlanScreen extends StatefulWidget {
  const CreditPlanScreen({super.key, this.controller});

  final AppController? controller;

  @override
  State<CreditPlanScreen> createState() => _CreditPlanScreenState();
}

class _CreditPlanScreenState extends State<CreditPlanScreen>
    with WidgetsBindingObserver {
  static const _module = '/jwapp/sys/xywccx/*default/index.do';
  WebViewController? _web;
  List<CreditPlan> _plans = [];
  SharedPreferences? _prefs;
  final _saving = <String>{};
  bool _showSchoolPage = false;
  bool _loading = true;
  bool _failed = false;
  bool _readingPlan = false;
  Timer? _statusTimer;
  bool get _expired => _plans.any((plan) => plan.sessionExpired);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller?.addListener(_refreshStatuses);
    _open();
  }

  void _refreshStatuses() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _statusTimer?.cancel();
    if (state == AppLifecycleState.resumed) _refreshStatuses();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    widget.controller?.removeListener(_refreshStatuses);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _scheduleStatusUpdate(DateTime now) {
    _statusTimer?.cancel();
    final app = widget.controller;
    if (app == null ||
        _plans.isEmpty ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
      return;
    var next = DateTime(now.year, now.month, now.day + 1);
    void consider(DateTime? date) {
      if (date != null && date.isAfter(now) && date.isBefore(next)) next = date;
    }

    for (final term in _plans.map((p) => p.currentTerm).toSet()) {
      for (final exam in app.examsBySemester[term] ?? const <Exam>[]) {
        if (exam.hasPublishedDate) {
          consider(exam.startsAt);
          consider(exam.endsAt);
        }
      }
    }
    for (final section in app.sectionTimes.values) {
      consider(clockTimesOn(now, section).lastOrNull);
    }
    _statusTimer = Timer(next.difference(now), _refreshStatuses);
  }

  Future<void> _open() async {
    setState(() {
      _showSchoolPage = false;
      _failed = false;
      _readingPlan = false;
      _loading = true;
      _plans = [];
    });
    try {
      _prefs = await SharedPreferences.getInstance();
      final route = await SessionStore.readLoginRoute();
      final base = route?.base ?? 'https://iedu.jlu.edu.cn';
      final web = WebViewController();
      await web.setOverScrollMode(WebViewOverScrollMode.never);
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.addJavaScriptChannel(
        'CreditPlans',
        onMessageReceived: (msg) {
          if (!mounted || _web != web || !_readingPlan) return;
          final parsed = CreditPlan.fromMessage(msg.message);
          setState(() => _plans = parsed);
        },
      );
      await web.setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (!mounted || _web != web) return;
            setState(() {
              _readingPlan = false;
              _plans = [];
              _loading = true;
            });
          },
          onPageFinished: (url) async {
            if (!mounted || _web != web) return;
            setState(() => _loading = false);
            final location = Uri.tryParse(url);
            if (location != null &&
                JluLoginRoute.fromUrl(url)?.base == base &&
                location.path == Uri.parse('$base$_module').path) {
              _readingPlan = true;
              // If the school changes the page structure its own view stays usable.
              try {
                await web.runJavaScript(_readPlanCards);
              } catch (_) {}
            }
          },
          onWebResourceError: (error) {
            if (mounted && _web == web && error.isForMainFrame == true) {
              setState(() => _failed = true);
            }
          },
        ),
      );
      if (!mounted) return;
      setState(() => _web = web);
      await web.loadRequest(Uri.parse('$base$_module?EMAP_LANG=zh#/xywccx'));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _reauthenticate() async {
    final controller = widget.controller;
    if (controller == null) return _open();
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('重新登录')),
          body: LoginScreen(controller: controller, forceLogin: true),
        ),
      ),
    );
    if (mounted && ok == true) await _open();
  }

  Future<void> _loadCourses(
    CreditPlan plan,
    CreditGroup group, [
    String? term,
  ]) async {
    final web = _web;
    if (_expired || !_readingPlan || web == null || plan.token == null) return;
    final request = jsonEncode({
      'token': plan.token,
      'group': group.id,
      if (term != null) 'retryTerm': term,
      'terms': [
        if (widget.controller?.ownsAcademicData(plan.ownerKey) == true)
          for (final term in widget.controller!.semesters) term.id,
      ],
    });
    try {
      await web.runJavaScript('window.jluCloudReadCourses?.($request)');
    } catch (_) {
      if (mounted && web == _web) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('未能打开课程明细，请重新进入模块')));
      }
    }
  }

  Future<void> _editGoal(CreditPlan plan) async {
    final key = plan.goalKey;
    final prefs = _prefs;
    if (key == null || prefs == null || _saving.contains(key)) return;
    final change = await editCreditTarget(context, plan, prefs.getDouble(key));
    if (change == null ||
        !mounted ||
        !_readingPlan ||
        !_plans.any((current) => current.goalKey == key)) {
      return;
    }

    setState(() => _saving.add(key));
    try {
      final value = change.target;
      final ok = value == null
          ? await prefs.remove(key)
          : await prefs.setDouble(key, value);
      if (!ok) throw StateError('写入失败');
    } catch (_) {
      try {
        await prefs.reload();
      } catch (_) {
        // The local preferences service can also be unavailable for reads.
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('个人目标未能保存，请重试')));
      }
    } finally {
      if (mounted) setState(() => _saving.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    final summary = _plans.isNotEmpty && !_showSchoolPage;
    final now = DateTime.now();
    _scheduleStatusUpdate(now);
    return Scaffold(
      appBar: AppBar(
        title: const Text('培养方案学分'),
        actions: [
          if (summary && !_loading)
            IconButton(
              tooltip: '刷新培养方案',
              icon: const Icon(Icons.refresh),
              onPressed: _open,
            ),
          if (!_failed && _plans.isNotEmpty)
            TextButton(
              onPressed: () =>
                  setState(() => _showSchoolPage = !_showSchoolPage),
              child: Text(summary ? '教务原页' : '学分概览'),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_expired)
            MaterialBanner(
              content: const Text('教务登录已过期，请重新登录后查看选课记录。'),
              actions: [
                TextButton(
                  onPressed: _reauthenticate,
                  child: const Text('重新登录'),
                ),
              ],
            ),
          if (!_expired &&
              summary &&
              widget.controller != null &&
              _plans.any(
                (p) =>
                    p.ownerKey != null &&
                    !widget.controller!.ownsAcademicData(p.ownerKey),
              ))
            MaterialBanner(
              content: const Text('同步当前账号的课表、考试和成绩后，可核对课程状态。'),
              actions: [
                TextButton(
                  onPressed: widget.controller!.syncing
                      ? null
                      : () async {
                          final app = widget.controller!;
                          await refreshAcademicData(context, app);
                          if (mounted &&
                              _plans.any(
                                (p) => app.ownsAcademicData(p.ownerKey),
                              )) {
                            await _open();
                          }
                        },
                  child: const Text('同步教务数据'),
                ),
              ],
            ),
          Expanded(
            child: _failed
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('暂时无法打开教务系统'),
                        TextButton(onPressed: _open, child: const Text('重试')),
                      ],
                    ),
                  )
                : Stack(
                    children: [
                      if (web != null)
                        Positioned.fill(
                          child: Offstage(
                            offstage: summary,
                            child: WebViewWidget(controller: web),
                          ),
                        ),
                      if (_loading) const LinearProgressIndicator(),
                      if (summary)
                        ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            for (final plan in _plans)
                              CreditPlanCard(
                                key: ValueKey(plan.goalKey ?? plan.name),
                                plan: plan,
                                personalTarget: plan.goalKey == null
                                    ? null
                                    : _prefs?.getDouble(plan.goalKey!),
                                onExpand: (group) => _loadCourses(plan, group),
                                onRetryTerm: (group, term) =>
                                    _loadCourses(plan, group, term),
                                courseStatus: (course) =>
                                    widget.controller?.planCourseStatus(
                                      course,
                                      plan.currentTerm,
                                      now,
                                      ownerKey: plan.ownerKey,
                                    ) ??
                                    course.status(plan.currentTerm),
                                onRetry: _open,
                                onEdit: _saving.contains(plan.goalKey)
                                    ? null
                                    : () => _editGoal(plan),
                              ),
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('总学分达标后，仍须满足培养方案中的课程和分项要求。'),
                            ),
                          ],
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

const _readPlanCards = r'''
(() => {
  if (window.jluCloudCreditPlanObserver) return;
  let previous = '';
  const breakdowns = new Map();
  const plans = new Map();
  const termPattern = /^\d{4}-\d{4}-[1-9]$/;
  let expired = false;
  function expire() {
    expired = true;
    publish();
    throw Error('SESSION_EXPIRED');
  }
  async function readRows(action, params, {timeout = 30000, url = new URL('../modules/xywccx/'+action+'.do',location.href)} = {}) {
    const rows = [];
    const pages = new Set();
    if (expired) throw Error('SESSION_EXPIRED');
    for (let page = 1; ; page++) {
      const response = await fetch(url.href, {
        method: 'POST', cache: 'no-store', headers: {'X-Requested-With': 'XMLHttpRequest'},
        body: new URLSearchParams({...params, pageNumber: page, pageSize: 100}),
        signal: AbortSignal.timeout(timeout)
      });
      if (response.status === 401 || /\/(?:login|signin|authserver)(?:\/|$)/i.test(new URL(response.url).pathname)) expire();
      if (!response.ok) throw Error('HTTP_'+response.status);
      const body = await response.text();
      if (/^\s*</.test(body) && /统一身份认证|密码登录|type=["']password/i.test(body)) expire();
      const data = JSON.parse(body);
      if (data.success === false && /会话.*过期|重新登录|未登录/.test(String(data.message))) expire();
      const result = data.datas?.[action];
      if (!Array.isArray(result?.rows)) throw Error();
      const signature = JSON.stringify(result.rows);
      if (pages.has(signature)) throw Error();
      pages.add(signature);
      rows.push(...result.rows);
      if (result.totalSize == null || Number(result.totalSize) < 0 ? result.rows.length < 100 : rows.length >= Number(result.totalSize)) return rows;
      if (!result.rows.length || !Number.isFinite(Number(result.totalSize ?? 0))) throw Error();
    }
  }

  function groupTree(rows, planId, nodes) {
    const parents = new Map();
    for (const row of rows) {
      if (String(row.PYFADM) !== planId || !row.KZM || row.KZH == null) continue;
      const id = String(row.KZH);
      if (nodes.has(id)) continue;
      nodes.set(id, {id, name: row.KZM, earned: row.WCXF, required: row.YQXF, children: []});
      parents.set(id, String(row.FKZH));
    }
    const roots = [];
    for (const [id, node] of nodes) {
      const parent = parents.get(id);
      if (parent === '-1' || parent === planId) roots.push(node);
      else if (parent !== id) nodes.get(parent)?.children.push(node);
    }
    return roots;
  }

  // The school's course table can be read once for the plan. KZH identifies the
  // group that owns a course, including when two groups have the same name.
  async function loadCatalogue(plan) {
    const {XNXQDM, ...params} = plan.params;
    const rows = await readRows('cxscfakzkchxkqkx', {...params, '*order': '+SFTG,+KCH'});
    const grouped = new Map();
    for (const row of rows) {
      const id = String(row.KZH);
      if (!plan.nodes.has(id) || String(row.PYFADM) !== params.PYFADM ||
          (row.XH && String(row.XH) !== plan.account) || !row.KCM) continue;
      if (!grouped.has(id)) grouped.set(id, new Map());
      const codes = grouped.get(id);
      const code = String(row.KCH ?? '');
      const key = code || Symbol();
      const course = codes.get(key) || {code, name: row.KCM, credits: row.XF, statuses: [], terms: {}};
      const status = String(row.SFTG);
      if (!course.statuses.includes(status)) course.statuses.push(status);
      if (termPattern.test(row.XNXQDM) && ['0','1','3','4'].includes(status)) {
        if (course.terms[row.XNXQDM] !== '1') course.terms[row.XNXQDM] = status;
      }
      codes.set(key, course);
    }
    const names = new Map();
    for (const courses of grouped.values()) {
      for (const c of courses.values()) {
        if (!names.has(c.name)) names.set(c.name, new Set());
        names.get(c.name).add(c.code);
      }
    }
    for (const [id, node] of plan.nodes) {
      node.courses = [...(grouped.get(id)?.values() || [])];
      for (const c of node.courses) c.uniqueName = !!c.code && names.get(c.name).size === 1;
      if (!node.courseState && node.courses.every(c => c.statuses.includes('1'))) {
        node.courseState = 'ready';
      }
    }
  }

  function ensureCatalogue(plan) {
    plan.catalogue ??= loadCatalogue(plan).catch(e => { plan.catalogue = null; throw e; });
    return plan.catalogue;
  }

  // Timetables may date an undated enrollment. Verify the plan owner and exact course code.
  async function checkTimetables(plan, courses, terms) {
    const undated = courses.filter(c => c.code && c.statuses.includes('4') &&
      !c.statuses.includes('1') && !Object.values(c.terms).includes('4'));
    if (!undated.length || !terms.length) return;
    const url = new URL(location.href.split('/jwapp/')[0]+'/jwapp/sys/wdkb/modules/xskcb/cxxszhxqkb.do');
    if (url.hostname === 'vpn.jlu.edu.cn') url.search = 'vpn-12-o2-iedu.jlu.edu.cn';
    for (const term of terms) {
      if (!plan.timetables.has(term)) {
        const result = readRows('cxxszhxqkb',{XNXQDM:term},{url})
          .then(rows => new Set(rows.filter(r => String(r.XH) === plan.account && r.XNXQDM === term)
            .map(r => String(r.KCH ?? ''))))
          .catch(e => {plan.timetables.delete(term); throw e;});
        plan.timetables.set(term, result);
      }
      try { await plan.timetables.get(term); }
      catch (e) { if (expired) throw e; return; }
    }
    for (const c of undated) {
      const matches = [];
      for (const term of terms) if ((await plan.timetables.get(term)).has(c.code)) matches.push(term);
      if (matches.length === 1 && !c.terms[matches[0]]) c.timetableTerm = matches[0];
    }
  }

  window.jluCloudReadCourses = async ({token, group, terms, retryTerm}) => {
    const plan = plans.get(token);
    const node = plan?.nodes.get(group);
    if (expired || !node || plan.account !== window.userId?.trim() ||
        ['loading','history','ready'].includes(node.courseState)) return;
    const params = {...plan.params, KZH: group};
    // The term lookup often omits the scope columns. Join only to course codes
    // already returned for this specific plan and group; reject conflicting echoes.
    const belongs = row => (!row.KZH || String(row.KZH) === group) &&
      (!row.PYFADM || String(row.PYFADM) === params.PYFADM) &&
      (!row.XH || String(row.XH) === plan.account);
    if (retryTerm && !node.termErrors?.[retryTerm]) return;
    node.retryTerm = retryTerm;
    node.courseState = 'loading';
    publish();
    try {
      await ensureCatalogue(plan);
      const courses = new Map(node.courses.filter(c => c.code).map(c => [c.code, c]));
      const needsHistory = node.courses.some(c => !c.statuses.includes('1'));
      if (!needsHistory) {
        node.courseState = 'ready';
      } else {
        node.courseState = 'history';
        publish();
        const current = plan.result.currentTerm;
        const query = new Set([current, plan.params.XNXQDM, ...terms]);
        // A future opportunity is displayed only if the school returns a dated row.
        if (termPattern.test(current)) {
          const [year, end, part] = current.split('-').map(Number);
          if (part === 1) query.add(year+'-'+end+'-2');
          if (part === 2) query.add((year+1)+'-'+(end+1)+'-1');
        }
        const checked = plan.checkedTerms.get(group) || new Set();
        plan.checkedTerms.set(group, checked);
        const pending = (retryTerm ? [retryTerm] : [...query]).filter(t => termPattern.test(t) && !checked.has(t));
        node.termErrors ??= {};
        async function worker() {
          while (pending.length && !expired && window.userId?.trim() === plan.account) {
            const term = pending.shift();
            try {
              const records = await readRows('cxsxkqk', {...params, XNXQDM: term}, {timeout: retryTerm ? 90000 : 30000});
              for (const row of records.filter(belongs)) {
                const c = courses.get(String(row.KCH));
                if (!c || row.XNXQDM !== term || !['3','4'].includes(String(row.SFTG))) continue;
                if (!['0','1','4'].includes(c.terms[term])) c.terms[term] = String(row.SFTG);
              }
              checked.add(term);
              delete node.termErrors[term];
              publish();
            } catch (e) {
              if (!expired) node.termErrors[term] = e.name === 'TimeoutError' ? 'timeout' : 'failed';
            }
          }
        }
        await Promise.all([worker(),worker()]);
        if (!expired) {
          await checkTimetables(plan,node.courses,[...query].filter(t => termPattern.test(t)));
        }
        delete node.retryTerm;
        node.courseState = expired ? 'expired' : Object.keys(node.termErrors).length ? 'partial' : 'ready';
      }
    } catch (_) { node.courseState = expired ? 'expired' : 'error'; }
    publish();
  };
  function groupsFor(account, details) {
    const planId = details?.getAttribute('pyfadm');
    const cohort = details?.getAttribute('bynjdm');
    if (!account || !planId || !cohort) return {groupState: 'error'};
    const term = window.CURRENT_XYWCCX_XKXNXQ || window.CURRENT_XYWCCX_DQXNXQ || '';
    const key = JSON.stringify([account, planId, cohort, term]);
    if (breakdowns.has(key)) return breakdowns.get(key);
    const token = String(plans.size + 1);
    const result = {groupState: 'loading', token, currentTerm: window.CURRENT_XYWCCX_DQXNXQ || ''};
    const params = {XH: account, PYFADM: planId, BYNJDM: cohort, SCLBDM: '04', XNXQDM: term};
    const nodes = new Map();
    plans.set(token, {account, params, nodes, result, checkedTerms: new Map(), timetables: new Map()});
    breakdowns.set(key, result);
    (async () => {
      try {
        const rows = await readRows('cxscfakz', params);
        result.groups = groupTree(rows, planId, nodes);
        result.groupState = 'ready';
        // Module headers need the catalogue even before the first expansion.
        // Detailed semester history remains on demand; opening a group retries failures.
        if (nodes.size) ensureCatalogue(plans.get(token)).then(publish, () => {});
      } catch (_) {
        result.groupState = expired ? 'expired' : 'error';
      }
      queueMicrotask(publish);
    })();
    return result;
  }
  function publish() {
    const rows = Array.from(document.querySelectorAll('#xywccx-index-card .bh-card'), card => {
      const fields = {};
      for (const key of card.querySelectorAll('.sc-panel-thingNoImg-1-subjectKey')) {
        fields[key.textContent.trim().replace(/[:：]$/, '')] = key.nextElementSibling?.textContent.trim();
      }
      const account = typeof window.userId === 'string' ? window.userId.trim() : null;
      const details = card.querySelector('[data-action="查看详情"][pyfadm]');
      return {
        account, sessionExpired: expired,
        planId: (details || card.querySelector('[pyfadm]'))?.getAttribute('pyfadm'),
        ...groupsFor(account, details),
        name: card.querySelector('.sc-panel-thingNoImg-1-title')?.textContent.trim(),
        earned: fields['已获学分'], required: fields['所需学分']
      };
    });
    const payload = JSON.stringify(rows);
    if (payload !== previous) {
      previous = payload;
      CreditPlans.postMessage(payload);
    }
  }
  const observer = new MutationObserver(publish);
  observer.observe(document.body, {subtree:true, childList:true, characterData:true});
  window.jluCloudCreditPlanObserver = observer;
  publish();
})();
''';
