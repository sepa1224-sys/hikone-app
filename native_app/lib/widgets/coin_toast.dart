import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// コインを受け取ったときの小さな通知
void showCoinToast(BuildContext context, int reward, {String? label}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        duration: const Duration(seconds: 2),
        content: Row(
          children: [
            const Icon(Icons.monetization_on, color: Color(0xFFFFC94A), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label == null ? '+$reward コイン' : '$label　+$reward コイン',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
}

/// 失敗などの短いお知らせ
void showInfoToast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)));
}
