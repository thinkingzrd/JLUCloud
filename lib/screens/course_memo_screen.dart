import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../data/app_controller.dart';
import '../models/models.dart';

class CourseMemoScreen extends StatefulWidget {
  const CourseMemoScreen({
    super.key,
    required this.controller,
    required this.courseName,
  });

  final AppController controller;
  final String courseName;

  @override
  State<CourseMemoScreen> createState() => _CourseMemoScreenState();
}

class _CourseMemoScreenState extends State<CourseMemoScreen> {
  final _picker = ImagePicker();
  late final TextEditingController _textController;
  late List<String> _images;
  Timer? _saveTimer;
  late final String? _memoKey;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _memoKey = widget.controller.memoKey(widget.courseName);
    final memo = widget.controller.memoFor(widget.courseName);
    _textController = TextEditingController(text: memo.text);
    _images = List.of(memo.imagePaths);
    _restoreLostImages();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_memoKey == null) return;
    await widget.controller.setCourseMemo(
      widget.courseName,
      CourseMemo(text: _textController.text.trim(), imagePaths: _images),
      expectedKey: _memoKey,
    );
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _save);
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    _saveTimer?.cancel();
    await _save();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _restoreLostImages() async {
    final response = await _picker.retrieveLostData();
    if (response.isEmpty || response.files == null) return;
    await _importImages(response.files!);
  }

  Future<void> _pickGallery() async {
    final remaining = 9 - _images.length;
    if (remaining <= 0) return;
    final files = await _picker.pickMultiImage(
      imageQuality: 85,
      maxWidth: 2048,
      limit: remaining,
    );
    await _importImages(files.take(remaining).toList());
  }

  Future<void> _takePhoto() async {
    if (_images.length >= 9) return;
    final file = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 2048,
    );
    if (file != null) await _importImages([file]);
  }

  Future<void> _importImages(List<XFile> files) async {
    if (files.isEmpty || _images.length >= 9) return;
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}course_memos',
    );
    await directory.create(recursive: true);
    final added = <String>[];
    for (
      var i = 0;
      i < files.length && _images.length + added.length < 9;
      i++
    ) {
      final source = files[i];
      final dot = source.name.lastIndexOf('.');
      final extension = dot >= 0 ? source.name.substring(dot) : '.jpg';
      final target =
          '${directory.path}${Platform.pathSeparator}'
          '${DateTime.now().microsecondsSinceEpoch}_$i$extension';
      await File(source.path).copy(target);
      added.add(target);
    }
    if (!mounted || added.isEmpty) return;
    setState(() => _images.addAll(added));
    await _save();
  }

  Future<void> _removeImage(String path) async {
    setState(() => _images.remove(path));
    await _save();
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  void _preview(String path) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 5,
          child: Image.file(File(path), fit: BoxFit.contain),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, _) => _close(),
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: _close,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(widget.courseName, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: '保存',
              onPressed: _close,
              icon: const Icon(Icons.check),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            TextField(
              controller: _textController,
              onChanged: (_) => _scheduleSave(),
              minLines: 6,
              maxLines: 14,
              decoration: const InputDecoration(
                hintText: '记录作业、复习重点、课堂提醒……',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _images.length >= 9 ? null : _pickGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('相册'),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _images.length >= 9 ? null : _takePhoto,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('拍照'),
                ),
                const Spacer(),
                Text(
                  '${_images.length}/9',
                  style: TextStyle(color: scheme.outline),
                ),
              ],
            ),
            if (_images.isNotEmpty) ...[
              const SizedBox(height: 14),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: _images.length,
                itemBuilder: (context, index) {
                  final path = _images[index];
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      InkWell(
                        onTap: () => _preview(path),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(
                            File(path),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              color: scheme.surfaceContainerHigh,
                              child: const Icon(Icons.broken_image_outlined),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: IconButton.filled(
                          visualDensity: VisualDensity.compact,
                          tooltip: '删除图片',
                          onPressed: () => _removeImage(path),
                          icon: const Icon(Icons.close, size: 17),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
