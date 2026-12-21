import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../../core/network/trocly_http.dart';
import '../../../../core/i18n/app_translations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/primary_button.dart';
import '../../../../core/widgets/trocly_bottom_nav.dart';
import '../../../../core/widgets/trocly_brand_header.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({Key? key}) : super(key: key);

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  final _detailsController = TextEditingController();
  String _selectedReason = 'fraud';
  bool _isSubmitting = false;

  final Map<String, String> _reasonKeys = const {
    'fraud': 'report_reason_fraud',
    'spam': 'report_reason_spam',
    'inappropriate_images': 'report_reason_images',
    'abusive_content': 'report_reason_abusive',
    'other': 'report_reason_other',
  };

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    final args = Get.arguments is Map ? Map<String, dynamic>.from(Get.arguments) : {};
    final listingId = args['listingId']?.toString();
    final userId = args['userId']?.toString();

    try {
      final resp = await TroclyHttp.post(
        '/reports',
        body: jsonEncode({
          if (listingId != null && listingId.isNotEmpty) 'reportedListingId': listingId,
          if (userId != null && userId.isNotEmpty) 'reportedUserId': userId,
          'reportType': _selectedReason,
          'description': _detailsController.text.trim(),
        }),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        Get.back();
        Get.snackbar('report_sent_title'.tr, 'report_sent_body'.tr);
      } else {
        final err = jsonDecode(resp.body);
        Get.snackbar('error'.tr, TroclyHttp.extractErrorMessage(err) ?? ArabicContentHelper.msg('Impossible d\'envoyer le signalement', 'تعذّر إرسال البلاغ'));
      }
    } catch (e) {
      Get.snackbar('error'.tr, TroclyHttp.networkErrorMessage());
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgOf(context),
      bottomNavigationBar: const TroclyBottomNav(currentIndex: 4),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Get.back(),
        ),
        title: TroclyAppBarTitle(pageTitle: 'report_title'.tr),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('report_heading'.tr, style: AppTypography.serif(size: 25)),
                  const SizedBox(height: 6),
                  Text(
                    'report_confidential'.tr,
                    style: AppTypography.sans(
                        size: 13, color: AppColors.subTextOf(context)),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.lineOf(context)),
                    ),
                    child: Column(
                      children: _reasonKeys.entries.map((entry) {
                        final selected = entry.key == _selectedReason;
                        final isLast = entry.key == _reasonKeys.keys.last;
                        return Column(
                          children: [
                            InkWell(
                              onTap: () => setState(() => _selectedReason = entry.key),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: selected
                                              ? AppColors.inkOf(context)
                                              : AppColors.borderStrongOf(context),
                                          width: selected ? 5.5 : 1.4,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        entry.value.tr,
                                        style: AppTypography.sans(
                                          size: 13.5,
                                          weight: selected ? FontWeight.w600 : FontWeight.w400,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (!isLast) const Divider(),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'report_details_label'.tr,
                    style: AppTypography.sans(
                      size: 12.5,
                      weight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _detailsController,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'report_details_hint'.tr,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.bgOf(context),
              border: Border(top: BorderSide(color: AppColors.lineOf(context))),
            ),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: SafeArea(
              top: false,
              child: PrimaryButton(
                label: 'report_submit'.tr,
                isLoading: _isSubmitting,
                onPressed: _submit,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
