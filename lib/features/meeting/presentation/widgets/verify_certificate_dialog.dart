import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../core/network/trocly_http.dart';
import '../../../../core/i18n/app_translations.dart';
import '../../../../core/theme/app_theme.dart';

/// Opens the public swap certificate verification dialog (`TRC-XXXXXXXX`).
///
/// Queries `GET /meetings/verify/:ref` with URL-encoded input and a 15-second timeout,
/// displaying masked participant names and verified Safe Zone details.
Future<void> showVerifyCertificateDialog(BuildContext context) async {
  final isAr = ArabicContentHelper.isArabic;
  final ctrl = TextEditingController();
  String? resultText;
  bool checking = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => AlertDialog(
        title: Text(isAr ? 'التحقق من الشهادة' : 'Vérifier un certificat'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                hintText: 'Ex: TRC-A1B2C3',
                labelText: isAr ? 'رقم الشهادة' : 'Référence du certificat',
              ),
            ),
            if (resultText != null) ...[
              const SizedBox(height: 12),
              Text(
                resultText!,
                style: AppTypography.sans(size: 12.5, weight: FontWeight.w600),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isAr ? 'إغلاق' : 'Fermer'),
          ),
          ElevatedButton(
            onPressed: checking
                ? null
                : () async {
                    final ref = ctrl.text.trim();
                    if (ref.isEmpty) return;
                    setModalState(() => checking = true);
                    try {
                      final res = await TroclyHttp.get(
                        '/meetings/verify/${Uri.encodeComponent(ref)}',
                        auth: false,
                        timeout: const Duration(seconds: 15),
                      );
                      final data = jsonDecode(res.body);
                      if (res.statusCode == 200 && data['verified'] == true) {
                        final who = data['participantsMasked'] ??
                            data['participants'] ??
                            '';
                        setModalState(() {
                          resultText = isAr
                              ? 'صالح: $who (${data['location'] ?? 'مكان آمن'})'
                              : 'Valide : $who (${data['location'] ?? 'Lieu sûr'})';
                          checking = false;
                        });
                      } else {
                        setModalState(() {
                          resultText = isAr
                              ? 'الشهادة غير موجودة أو غير مصادق عليها.'
                              : 'Certificat introuvable ou non validé.';
                          checking = false;
                        });
                      }
                    } catch (_) {
                      setModalState(() {
                        resultText = isAr
                            ? 'خطأ في الشبكة أثناء التحقق.'
                            : 'Erreur réseau lors de la vérification.';
                        checking = false;
                      });
                    }
                  },
            child: Text(
              checking
                  ? (isAr ? 'جاري التحقق…' : 'Vérification…')
                  : (isAr ? 'تحقق' : 'Vérifier'),
            ),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
}
