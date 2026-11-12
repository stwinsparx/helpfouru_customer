/// A single policy document from `GET /policy/:policyId`.
class Policy {
  const Policy({
    required this.id,
    required this.title,
    required this.htmlContent,
  });

  final int id;
  final String title;

  /// The policy body as an HTML fragment (headings, lists, `<strong>`,
  /// escaped entities) — rendered as real markup rather than plain text,
  /// since the backend authors it as a structured document.
  final String htmlContent;

  factory Policy.fromJson(Map<String, dynamic> json) => Policy(
    id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
    title: json['title'] as String? ?? '',
    htmlContent: json['html_content'] as String? ?? '',
  );
}
