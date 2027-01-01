import 'package:flutter/material.dart';

import '../core/theme.dart';

class AdviceNotice extends StatelessWidget {
  const AdviceNotice({super.key});

  @override
  Widget build(BuildContext context) => Text(
        'Written by an AI model from the headline and description. Not investment advice.',
        style: context.text.bodySmall,
      );
}
