import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/market/market_models.dart';
import '../../domain/shelf/shelf_models.dart';
import '../../providers/shelf_provider.dart';

/// 市场 → 书架的一键收藏。返回新加入的书；已存在时返回已有的那本。
///
/// 不再需要平台授权：市场只提供公开榜单信息，收藏只记录书名与来源，
/// 不会读取或搬运平台正文。
Future<ShelfBook?> addMarketBookToShelf(
  BuildContext context,
  WidgetRef ref,
  MarketBook book,
  MarketPlatform platform,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);

  final existing = ref
      .read(shelfProvider)
      .books
      .where((b) => b.title == book.title && b.platformId == platform.id);
  if (existing.isNotEmpty) {
    messenger?.showSnackBar(
      SnackBar(content: Text('《${book.title}》已在书架里')),
    );
    return existing.first;
  }

  try {
    final entry =
        await ref.read(shelfProvider.notifier).addFromMarket(book, platform);
    messenger?.showSnackBar(
      SnackBar(content: Text('已加入书架：${book.title} · 来自${platform.name}')),
    );
    return entry;
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('加入书架失败：$e')));
    return null;
  }
}
