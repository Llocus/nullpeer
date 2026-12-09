import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';

abstract class GalleryItem {
  String get id;
  bool get isVideo;
  Duration get duration;
  Future<Uint8List?> thumbnail(int side);
  Future<File?> file();
}

enum GalleryAccess { granted, limited, denied }

abstract class GallerySource {
  bool get available;
  Future<GalleryAccess> requestAccess();
  Future<List<GalleryItem>> recent({required int page, required int size});
  Future<void> openSettings();
}

class SystemGallerySource implements GallerySource {
  AssetPathEntity? _all;

  @override
  bool get available => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  Future<GalleryAccess> requestAccess() async {
    final e = await PhotoManager.requestPermissionExtend();
    if (e == PermissionState.authorized) return GalleryAccess.granted;
    if (e == PermissionState.limited) return GalleryAccess.limited;
    return GalleryAccess.denied;
  }

  @override
  Future<List<GalleryItem>> recent({required int page, required int size}) async {
    _all ??= (await PhotoManager.getAssetPathList(
      onlyAll: true,
      type: RequestType.common,
      filterOption: FilterOptionGroup(orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)]),
    )).firstOrNull;
    final list = await _all?.getAssetListPaged(page: page, size: size) ?? const [];
    return [for (final a in list) _RealItem(a)];
  }

  @override
  Future<void> openSettings() => PhotoManager.openSetting();
}

class _RealItem implements GalleryItem {
  final AssetEntity _a;
  _RealItem(this._a);

  @override
  String get id => _a.id;

  @override
  bool get isVideo => _a.type == AssetType.video;

  @override
  Duration get duration => Duration(seconds: _a.duration);

  @override
  Future<Uint8List?> thumbnail(int side) => _a.thumbnailDataWithSize(ThumbnailSize.square(side));

  @override
  Future<File?> file() => _a.originFile;
}
