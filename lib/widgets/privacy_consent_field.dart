import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// "I agree to the Data Privacy Notice" checkbox (Data Privacy Act of 2012,
/// RA 10173). The form does not validate until it is ticked.
class PrivacyConsentField extends FormField<bool> {
  PrivacyConsentField({
    super.key,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool enabled = true,
  }) : super(
         initialValue: value,
         validator: (checked) => checked == true
             ? null
             : 'Please agree to the Data Privacy Notice to continue.',
         builder: (state) {
           final context = state.context;
           const green = Color(0xFF006633);

           void toggle(bool? checked) {
             final v = checked ?? false;
             state.didChange(v);
             onChanged(v);
           }

           return Column(
             crossAxisAlignment: CrossAxisAlignment.start,
             children: [
               Row(
                 crossAxisAlignment: CrossAxisAlignment.start,
                 children: [
                   Checkbox(
                     value: state.value ?? false,
                     activeColor: green,
                     onChanged: enabled ? toggle : null,
                   ),
                   Expanded(
                     child: Padding(
                       padding: const EdgeInsets.only(top: 12),
                       child: Text.rich(
                         TextSpan(
                           style: GoogleFonts.poppins(
                             fontSize: 11.5,
                             color: Colors.grey.shade800,
                           ),
                           children: [
                             const TextSpan(
                               text: 'I have read and agree to the ',
                             ),
                             TextSpan(
                               text: 'Data Privacy Notice',
                               style: const TextStyle(
                                 color: green,
                                 fontWeight: FontWeight.w600,
                                 decoration: TextDecoration.underline,
                               ),
                               recognizer: TapGestureRecognizer()
                                 ..onTap = () => showPrivacyNotice(context),
                             ),
                             const TextSpan(
                               text:
                                   ', and I allow Medina College to process '
                                   'my personal information for this purpose.',
                             ),
                           ],
                         ),
                       ),
                     ),
                   ),
                 ],
               ),
               if (state.hasError)
                 Padding(
                   padding: const EdgeInsets.only(left: 12),
                   child: Text(
                     state.errorText!,
                     style: GoogleFonts.poppins(
                       fontSize: 11,
                       color: Colors.red.shade700,
                     ),
                   ),
                 ),
             ],
           );
         },
       );
}

Future<void> showPrivacyNotice(BuildContext context) {
  Widget section(String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(body, style: GoogleFonts.poppins(fontSize: 12, height: 1.45)),
      ],
    ),
  );

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Data Privacy Notice',
        style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              section(
                'What we collect',
                'Your name, Student ID, contact number and Gmail address. '
                    'For alumni verification, also your course, year '
                    'graduated and a photo of your diploma or Transcript of '
                    'Records. When you request documents, the uploaded '
                    'requirements and payment receipts.',
              ),
              section(
                'Why we collect it',
                'To confirm your identity against the official school '
                    'records, to create and secure your SmartSchool account, '
                    'and to process and release the documents you request.',
              ),
              section(
                'Who can see it',
                'Only you and authorized Registrar staff and administrators '
                    'of Medina College. Your files are stored privately and '
                    'opened only with short-lived secure links. We do not '
                    'sell or share your data with third parties.',
              ),
              section(
                'How long we keep it',
                'Only as long as needed for these purposes or as required '
                    'by school record-keeping policies.',
              ),
              section(
                'Your rights',
                'Under the Data Privacy Act of 2012 (Republic Act No. '
                    '10173), you have the right to be informed, to access '
                    'and correct your data, to object, and to ask for its '
                    'deletion. For any concern, please contact the '
                    "Registrar's Office.",
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(
            'Close',
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              color: const Color(0xFF006633),
            ),
          ),
        ),
      ],
    ),
  );
}
