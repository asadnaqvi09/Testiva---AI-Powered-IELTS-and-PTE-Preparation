import 'package:flutter/material.dart';
import 'package:frontend/widgets/app_theme.dart';

class FeedbackInput extends StatelessWidget {
  final TextEditingController controller;
  final int currentRating;
  final String ratingLabel;
  final VoidCallback? onSubmit;
  final bool isSubmitting;

  const FeedbackInput({
    super.key,
    required this.controller,
    required this.currentRating,
    required this.ratingLabel,
    this.onSubmit,
    this.isSubmitting = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.cardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your Comments',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: AppTheme.primaryText(context),
            ),
          ),
          const SizedBox(height: 15),
          TextField(
            controller: controller,
            maxLines: 4,
            style: TextStyle(color: AppTheme.primaryText(context)),
            decoration: InputDecoration(
              hintText: 'Tell us about overall experience...',
              hintStyle: TextStyle(color: AppTheme.secondaryText(context)),
              fillColor: AppTheme.inputFill(context),
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          if (onSubmit != null) ...[
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: isSubmitting ? null : onSubmit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.brandBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                  elevation: 0,
                ),
                child: isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'Submit Feedback',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
