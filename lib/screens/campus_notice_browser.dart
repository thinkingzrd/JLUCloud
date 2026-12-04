import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../services/notice_attachment_service.dart';

/// Keeps the OA website and its navigation history inside the application.
class CampusNoticeBrowser extends StatefulWidget {
  const CampusNoticeBrowser({
    super.key,
    required this.url,
    this.active = true,
    this.focusContent = false,
  });

  final Uri url;
  final bool active;
  final bool focusContent;

  @override
  State<CampusNoticeBrowser> createState() => _CampusNoticeBrowserState();
}

class _CampusNoticeBrowserState extends State<CampusNoticeBrowser> {
  WebViewController? _controller;
  double _progress = 0;
  bool _canGoBack = false;
  String? _error;
  Timer? _downloadTimer;
  int? _downloadId;
  String? _downloadName;
  Uri? _downloadUrl;
  String? _downloadError;
  double? _downloadProgress;
  bool _downloadComplete = false;
  bool _preparing = false;
  bool _polling = false;
  bool get _downloadBusy =>
      _preparing ||
      (_downloadId != null && !_downloadComplete && _downloadError == null);

  @override
  void initState() {
    super.initState();
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      _controller = WebViewController()
        ..setOverScrollMode(WebViewOverScrollMode.never)
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..addJavaScriptChannel(
          'NoticeAttachments',
          onMessageReceived: _attachmentMessage,
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) {
              final uri = Uri.tryParse(request.url);
              if (uri != null &&
                  NoticeAttachmentService.isSchoolDownload(uri)) {
                _startDownload(uri, uri.pathSegments.last);
                return NavigationDecision.prevent;
              }
              return uri != null && ['http', 'https'].contains(uri.scheme)
                  ? NavigationDecision.navigate
                  : NavigationDecision.prevent;
            },
            onPageStarted: (_) {
              if (!mounted) return;
              setState(() {
                _error = null;
                _progress = 0;
              });
              _updateHistory();
            },
            onProgress: (value) {
              if (mounted) setState(() => _progress = value / 100);
            },
            onPageFinished: (url) async {
              final uri = Uri.tryParse(url);
              if (uri?.host == 'oa.jlu.edu.cn' &&
                  uri?.path ==
                      '/defaultroot/PortalInformation!getInformation.action') {
                await _controller!.runJavaScript(_attachmentBridge);
              }
              if (widget.focusContent &&
                  uri?.host == 'oa.jlu.edu.cn' &&
                  uri?.path ==
                      '/defaultroot/PortalInformation!getInformation.action') {
                await _controller!.runJavaScript(_focusNoticeContent);
              }
              if (mounted) setState(() => _progress = 1);
              _updateHistory();
            },
            onWebResourceError: (error) {
              if (mounted && error.isForMainFrame == true) {
                setState(() => _error = '网页加载失败，请检查网络后重试');
              }
            },
            onHttpError: (error) async {
              final currentUrl = await _controller!.currentUrl();
              if (mounted && error.request?.uri.toString() == currentUrl) {
                setState(() => _error = '学校服务器暂时无法访问，请重试');
              }
            },
          ),
        );
      _loadInitialPage();
    }
  }

  @override
  void dispose() {
    _downloadTimer?.cancel();
    super.dispose();
  }

  void _attachmentMessage(JavaScriptMessage message) {
    if (!mounted) return;
    try {
      final data = jsonDecode(message.message) as Map<String, dynamic>;
      switch (data['type']) {
        case 'preparing':
          if (_downloadBusy) return;
          setState(() {
            _preparing = true;
            _downloadName = data['name'] as String? ?? '通知附件';
            _downloadId = null;
            _downloadUrl = null;
            _downloadError = null;
            _downloadProgress = null;
            _downloadComplete = false;
          });
        case 'download':
          if (!_preparing) return;
          final url = Uri.tryParse(data['url'] as String? ?? '');
          if (url != null && NoticeAttachmentService.isSchoolDownload(url)) {
            _preparing = false;
            _startDownload(url, data['name'] as String? ?? '通知附件');
          }
        case 'error':
          if (!_preparing) return;
          setState(() {
            _preparing = false;
            _downloadError = data['message'] as String? ?? '附件下载失败';
          });
      }
    } catch (_) {
      // Ignore unrelated or malformed messages from a page.
    }
  }

  Future<void> _startDownload(Uri url, String name) async {
    if (_downloadBusy) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('请等待当前附件下载完成')));
      }
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('附件下载目前支持 Android 应用')));
      }
      return;
    }
    if (!mounted) return;
    _downloadTimer?.cancel();
    setState(() {
      _preparing = true;
      _downloadName = name;
      _downloadUrl = url;
      _downloadId = null;
      _downloadError = null;
      _downloadComplete = false;
      _downloadProgress = null;
    });
    try {
      final controller = _controller!;
      final download = await NoticeAttachmentService.download(
        url,
        name,
        userAgent: await controller.getUserAgent(),
        referer: await controller.currentUrl(),
      );
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _downloadId = (download['id'] as num).toInt();
        _downloadName = download['name'] as String;
      });
      _downloadTimer = Timer.periodic(
        const Duration(milliseconds: 750),
        (_) => _pollDownload(),
      );
      await _pollDownload();
    } catch (error) {
      if (mounted) {
        setState(() {
          _preparing = false;
          _downloadError = error is PlatformException
              ? error.message ?? '下载失败'
              : '附件下载失败，请重试';
        });
      }
    }
  }

  Future<void> _pollDownload() async {
    final id = _downloadId;
    if (id == null || _polling) return;
    _polling = true;
    try {
      final status = await NoticeAttachmentService.status(id);
      if (!mounted || _downloadId != id) return;
      final received = (status['received'] as num?)?.toDouble() ?? 0;
      final total = (status['total'] as num?)?.toDouble() ?? 0;
      setState(() {
        _downloadProgress = total > 0 ? (received / total).clamp(0, 1) : null;
        _downloadComplete = status['state'] == 'complete';
        if (status['state'] == 'failed') {
          _downloadError = status['message'] as String? ?? '附件下载失败';
        }
      });
      if (_downloadComplete || _downloadError != null) _downloadTimer?.cancel();
    } catch (_) {
      if (mounted) setState(() => _downloadError = '无法读取下载状态，请在系统下载目录查看');
      _downloadTimer?.cancel();
    } finally {
      _polling = false;
    }
  }

  Future<void> _fileAction(bool share) async {
    try {
      if (share) {
        await NoticeAttachmentService.share(_downloadId!, _downloadName!);
      } else {
        await NoticeAttachmentService.open(_downloadId!, _downloadName!);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? '请安装可打开此附件的软件')),
        );
      }
    }
  }

  static const _attachmentBridge = r'''
    (() => {
      if (window.__jluAttachmentBridge) return;
      window.__jluAttachmentBridge = true;
      let busy = false;
      const send = data => NoticeAttachments.postMessage(JSON.stringify(data));
      window.downloadthis = async function(element) {
        if (busy) return;
        busy = true;
        const name = element.title || element.textContent.trim();
        send({type:'preparing', name});
        const abort = new AbortController();
        const timer = setTimeout(() => abort.abort(), 20000);
        try {
          const post = (path, data) => fetch(path, {
            method:'POST', credentials:'same-origin', body:new URLSearchParams(data), signal:abort.signal
          }).then(response => {
            if (!response.ok) throw new Error('学校附件服务器暂时无法访问');
            return response;
          });
          const check = await (await post('/defaultroot/rd/download/CheckExist.jsp',
            {attsave:element.id, dateTemp:new Date().toString()})).json();
          if (check.exist !== 'yes') throw new Error('原站附件不存在或需要登录');
          const id = new URL(location.href).searchParams.get('id');
          const encoded = (await (await post('/defaultroot/rd/download/BASEEncoderAjax.jsp',
            {res:element.id+'@'+name+'@'+id})).text()).trim();
          if (!encoded || encoded.includes('<')) throw new Error('无法获取附件下载地址，请确认登录后重试');
          const url = new URL('/defaultroot/rd/download/attachdownload.jsp', location.origin);
          url.searchParams.set('res', encoded);
          send({type:'download', name, url:url.href});
        } catch (error) {
          send({type:'error', name, message:error.name === 'AbortError' ? '获取附件地址超时，请重试' : error.message});
        } finally { clearTimeout(timer); busy = false; }
      };
    })();
  ''';

  static const _focusNoticeContent = r'''
    (() => {
      const content = document.querySelector('.mainbox');
      if (!content || !content.querySelector('.content_box')) return;
      content.id = 'jlu-notice-content';
      document.body.appendChild(content);
      let style = document.getElementById('jlu-notice-layout');
      if (!style) {
        style = document.createElement('style');
        style.id = 'jlu-notice-layout';
        document.head.appendChild(style);
      }
      style.textContent = `
        html, body { width:758px!important; min-width:0!important;
          margin:0!important; padding:0!important; overflow:visible!important; }
        body > :not(#jlu-notice-content) { display:none!important; }
        #jlu-notice-content { width:758px!important; margin:0!important;
          padding:0!important; float:none!important; overflow:visible!important; }
        #jlu-notice-content .main_nr > div:first-child { display:none!important; }
      `;
      let viewport = document.querySelector('meta[name="viewport"]');
      if (!viewport) {
        viewport = document.createElement('meta');
        viewport.name = 'viewport';
        document.head.appendChild(viewport);
      }
      viewport.content = 'width=758, initial-scale=' + (screen.width / 758) +
        ', user-scalable=yes';
      window.scrollTo(0, 0);
    })();
  ''';

  Future<void> _loadInitialPage() async {
    final controller = _controller!;
    final platform = controller.platform;
    // OA uses a desktop-width layout; show the whole page before zooming in.
    if (platform is AndroidWebViewController) {
      await platform.setUseWideViewPort(true);
    }
    await controller.enableZoom(true);
    if (mounted) await controller.loadRequest(widget.url);
  }

  Future<void> _updateHistory() async {
    final canGoBack = await _controller!.canGoBack();
    if (mounted) setState(() => _canGoBack = canGoBack);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return const Center(child: Text('请在 Android 或 iOS 应用中查看原网页'));
    }
    return PopScope(
      canPop: !widget.active || !_canGoBack,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop && widget.active && await controller.canGoBack()) {
          await controller.goBack();
          await _updateHistory();
        }
      },
      child: Column(
        children: [
          if (_downloadName != null)
            Container(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _downloadName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  if (_downloadBusy) ...[
                    Text(
                      _preparing
                          ? '正在获取附件…'
                          : _downloadProgress == null
                          ? '正在下载…'
                          : '正在下载 ${(_downloadProgress! * 100).round()}%',
                      style: const TextStyle(fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(value: _downloadProgress),
                  ] else
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _downloadError ?? '已保存到系统下载目录',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        if (_downloadComplete) ...[
                          TextButton(
                            onPressed: () => _fileAction(false),
                            child: const Text('打开'),
                          ),
                          TextButton(
                            onPressed: () => _fileAction(true),
                            child: const Text('分享'),
                          ),
                        ] else
                          TextButton(
                            onPressed: () {
                              if (_downloadUrl != null) {
                                _startDownload(_downloadUrl!, _downloadName!);
                              } else {
                                setState(() => _downloadName = null);
                              }
                            },
                            child: Text(_downloadUrl != null ? '重试' : '关闭'),
                          ),
                        IconButton(
                          tooltip: '关闭下载提示',
                          iconSize: 16,
                          onPressed: () => setState(() => _downloadName = null),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          if (_progress < 1 && _error == null)
            LinearProgressIndicator(value: _progress == 0 ? null : _progress),
          if (_error != null)
            MaterialBanner(
              content: Text(_error!),
              actions: [
                TextButton(
                  onPressed: () {
                    setState(() => _error = null);
                    controller.reload();
                  },
                  child: const Text('重试'),
                ),
              ],
            ),
          Expanded(
            child: controller.platform is AndroidWebViewController
                ? WebViewWidget.fromPlatformCreationParams(
                    params:
                        AndroidWebViewWidgetCreationParams.fromPlatformWebViewWidgetCreationParams(
                          PlatformWebViewWidgetCreationParams(
                            controller: controller.platform,
                          ),
                          displayWithHybridComposition: true,
                        ),
                  )
                : WebViewWidget(controller: controller),
          ),
        ],
      ),
    );
  }
}
