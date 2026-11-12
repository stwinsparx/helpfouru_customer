/// A single question/answer row within a [FaqCategory], from
/// `GET /customer/faqs`.
class Faq {
  const Faq({required this.id, required this.question, this.answer});

  final int id;
  final String question;
  final String? answer;

  factory Faq.fromJson(Map<String, dynamic> json) => Faq(
    id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
    question: json['faq_name'] as String? ?? '',
    answer: json['faq_answer'] as String?,
  );
}

/// One category's worth of [Faq] rows, as `GET /customer/faqs` groups them.
class FaqCategory {
  const FaqCategory({required this.category, required this.faqs});

  final String category;
  final List<Faq> faqs;

  factory FaqCategory.fromJson(Map<String, dynamic> json) => FaqCategory(
    category: json['category'] as String? ?? '',
    faqs: (json['faqs'] as List<dynamic>? ?? [])
        .map((e) => Faq.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}
