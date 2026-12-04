import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/market/market_models.dart';
import '../../domain/shelf/shelf_models.dart';
import '../../providers/shelf_provider.dart';
import 'shelf_auth_dialog.dart';

/// 确保某个平台已授权；未授权时弹出授权流程。
Future<bool> ensureShelfAuth(
  BuildContext context,
  WidgetRef ref, {
  required String platformId,
  required String platformName,
}) async {
  final state = ref.read(shelfProvider);
  if (state.authorized(platformId)) return true;

  final account = await showShelfAuthDialog(
    context,
    platformName: platformName,
    initialAccount: state.accountOf(platformId)?.account,
  );
  if (account == null || account.trim().isEmpty) return false;
  if (!context.mounted) return false;

  await ref.read(shelfProvider.notifier).authorize(
        platformId: platformId,
        platformName: platformName,
        account: account,
      );
  return true;
}

/// 市场 → 书架的一键收藏。返回新加入的书；已存在时返回已有的那本。
Future<ShelfBook?> addMarketBookToShelf(
  BuildContext context,
  WidgetRef ref,
  MarketBook book,
  MarketPlatform platform,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ok = await ensureShelfAuth(
    context,
    ref,
    platformId: platform.id,
    platformName: platform.name,
  );
  if (!ok) return null;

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
  } on ShelfAuthRequired {
    return null;
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('加入书架失败：$e')));
    return null;
  }
}
