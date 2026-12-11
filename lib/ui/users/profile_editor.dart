import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_language.dart';
import '../../drama_social.dart';
import '../../local_store.dart';
import '../widgets/group_card.dart';

/// 个人资料编辑：只改昵称和简介，密码和权限留在「管理用户」里。
class ProfileEditor extends StatefulWidget {
  const ProfileEditor({super.key, required this.store});

  final LocalStore store;

  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  late final _name = TextEditingController(text: widget.store.profile.name);
  late final _bio = TextEditingController(text: widget.store.profile.bio);
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(_refresh);
    _bio.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  Future<void> _pickAvatar() async {
    if (_busy) return;
    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message ?? '$error');
      return;
    }
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return;
    final lower = file.name.toLowerCase();
    final ext = lower.endsWith('.png')
        ? 'png'
        : lower.endsWith('.webp')
        ? 'webp'
        : 'jpg';
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.saveAvatar(bytes, ext: ext);
      // 顺手同步到服务器，广场里显示同一张；传不上去也不妨碍本地换头像。
      unawaited(DramaSocial.uploadAvatar(bytes, ext: ext));
      if (mounted) setState(() {});
    } catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure is StateError ? failure.message : '$failure';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBanner() async {
    if (_busy) return;
    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message ?? '$error');
      return;
    }
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return;
    final lower = file.name.toLowerCase();
    final ext = lower.endsWith('.png')
        ? 'png'
        : lower.endsWith('.webp')
        ? 'webp'
        : 'jpg';
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.saveBanner(bytes, ext: ext);
      if (mounted) setState(() {});
    } catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure is StateError ? failure.message : '$failure';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name
      ..removeListener(_refresh)
      ..dispose();
    _bio
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final profile = widget.store.profile;
      await widget.store.saveProfile(
        id: profile.id,
        name: _name.text,
        sources: profile.sources.toList(),
        download: profile.download,
        browse: profile.browse,
        bio: _bio.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure is StateError ? failure.message : '$failure';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final profile = widget.store.profile;
    final name = _name.text.trim().isEmpty ? tr('黑白观众') : _name.text.trim();
    final bio = _bio.text.trim().isEmpty ? tr('还没有写简介') : _bio.text.trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('编辑资料')),
        actions: [
          TextButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? tr('保存中…') : tr('保存')),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          _PreviewCard(
            name: name,
            bio: bio,
            seed: profile.id,
            avatar: widget.store.avatarFile(profile),
            onChangeAvatar: _busy ? null : _pickAvatar,
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _busy ? null : _pickBanner,
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(tr('换主页背景')),
            ),
          ),
          const SizedBox(height: 8),
          GroupCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 18,
                  children: [
                    TextField(
                      controller: _name,
                      maxLength: 40,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: tr('用户名'),
                        hintText: tr('别人看到的名字'),
                        counterText: '${_name.text.length}/40',
                      ),
                    ),
                    TextField(
                      controller: _bio,
                      maxLength: 80,
                      minLines: 3,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: tr('个人简介'),
                        hintText: tr('一句话介绍自己，不写也行'),
                        counterText: '${_bio.text.length}/80',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Text(
                error,
                style: TextStyle(color: colors.error),
              ),
            ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              tr('头像可以点「换头像」自己选一张；密码和站源权限在「管理用户」里改。'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.name,
    required this.bio,
    required this.seed,
    this.avatar,
    this.onChangeAvatar,
  });
  final String name;
  final String bio;
  final String seed;
  final File? avatar;
  final VoidCallback? onChangeAvatar;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            _Avatar(name: name, seed: seed, image: avatar),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    bio,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: onChangeAvatar,
                    icon: const Icon(Icons.photo_camera_outlined, size: 16),
                    label: Text(tr('换头像')),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.seed, this.image});
  final String name;
  final String seed;
  final File? image;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final index = seed.codeUnits.fold<int>(0, (sum, unit) => sum + unit) % 4;
    final pairs = [
      [colors.primary, colors.tertiary],
      [colors.tertiary, colors.secondary],
      [colors.secondary, colors.primary],
      [colors.primary, colors.secondary],
    ];
    final initial = name.isEmpty
        ? '黑'
        : String.fromCharCode(name.runes.first);
    final initialText = Text(
      initial,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 22,
        fontWeight: FontWeight.w800,
      ),
    );
    final photo = image;
    return Container(
      width: 58,
      height: 58,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: pairs[index],
        ),
      ),
      child: photo == null
          ? initialText
          : Image.file(
              photo,
              width: 58,
              height: 58,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => initialText,
            ),
    );
  }
}
