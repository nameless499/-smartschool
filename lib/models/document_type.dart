class DocumentType {
  final String id;
  final String name;
  final String category;
  final double basePrice;
  final double additionalCopyPrice;
  final bool isActive;
  final String? description;
  final List<String> requiredDocuments; // 👈 NEW FIELD

  /// Who may request this document: 'All', or a comma list of categories
  /// from 'Student', 'Inactive', 'Alumni' and 'Former' (e.g.
  /// 'Student,Inactive,Former').
  final String availableTo;
  final DateTime createdAt;
  final DateTime updatedAt;

  DocumentType({
    required this.id,
    required this.name,
    required this.category,
    required this.basePrice,
    required this.additionalCopyPrice,
    required this.isActive,
    this.description,
    this.requiredDocuments = const [], // 👈 Default empty list
    this.availableTo = 'All',
    required this.createdAt,
    required this.updatedAt,
  });

  factory DocumentType.fromJson(Map<String, dynamic> json) {
    final rawRequired = json['required_documents'];
    return DocumentType(
      id: json['id'] as String,
      name: json['name'] as String,
      category: json['category'] as String? ?? 'Academic',
      basePrice: (json['base_price'] as num?)?.toDouble() ?? 0.0,
      additionalCopyPrice:
          (json['additional_copy_price'] as num?)?.toDouble() ?? 0.0,
      isActive: json['is_active'] as bool? ?? true,
      description: json['description'] as String?,
      // 👇 Parse required_documents safely
      requiredDocuments: rawRequired != null
          ? List<String>.from(rawRequired as List)
          : const [],
      availableTo: json['available_to'] as String? ?? 'All',
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'] as String)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'category': category,
      'base_price': basePrice,
      'additional_copy_price': additionalCopyPrice,
      'is_active': isActive,
      'description': description,
      'required_documents': requiredDocuments, // 👈 Include in payload
      'available_to': availableTo,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  String get formattedPrice => '₱${basePrice.toStringAsFixed(2)}';

  /// The fee for [copies]: the first copy at the base price, each extra copy
  /// at the extra-copy price. The database charges the same.
  double priceFor(int copies) =>
      copies < 1 ? 0 : basePrice + additionalCopyPrice * (copies - 1);

  /// The two groups students choose from: the Transcript of Records, and
  /// every other document under "Other Certificates".
  static const torGroup = 'Transcript of Records';
  static const otherGroup = 'Other Certificates';

  String get group => name.startsWith(torGroup) ? torGroup : otherGroup;

  /// [types] by [group], Transcript of Records first, each sorted by name.
  /// Empty groups are left out.
  static List<MapEntry<String, List<DocumentType>>> grouped(
    Iterable<DocumentType> types,
  ) => [
    for (final g in const [torGroup, otherGroup])
      if (types.where((t) => t.group == g).toList()
            ..sort((a, b) => a.name.compareTo(b.name))
          case final list when list.isNotEmpty)
        MapEntry(g, list),
  ];

  // 👇 Convenience getters
  bool get hasRequirements => requiredDocuments.isNotEmpty;
  int get requirementCount => requiredDocuments.length;

  static const categories = ['Student', 'Inactive', 'Alumni', 'Former'];

  static const categoryNames = {
    'Student': 'Current students',
    'Inactive': 'Inactive students',
    'Alumni': 'Alumni',
    'Former': 'Former students',
  };

  /// The categories this document is offered to.
  Set<String> get audience => availableTo == 'All'
      ? categories.toSet()
      : availableTo.split(',').map((c) => c.trim()).toSet();

  /// Whether a student in [studentCategory] ('Student', 'Inactive',
  /// 'Alumni' or 'Former') may request this document. The database enforces the same
  /// rule.
  bool isAvailableFor(String? studentCategory) {
    if (availableTo == 'All') return true;
    return audience.contains(studentCategory);
  }

  String get audienceLabel {
    if (availableTo == 'All') return 'Everyone';
    final names = [
      for (final c in categories)
        if (audience.contains(c)) categoryNames[c]!,
    ];
    return names.length == 1 ? '${names.first} only' : names.join(' & ');
  }

  /// Stores [selected] categories as 'All' or a comma list.
  static String audienceValue(Set<String> selected) =>
      selected.length == categories.length
      ? 'All'
      : [for (final c in categories) if (selected.contains(c)) c].join(',');
}
