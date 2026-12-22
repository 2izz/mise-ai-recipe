class GroceryItem {
  final String id;
  final String name;
  final String amountDisplay;
  final String aisle;
  final String? recipeId;
  final String? recipeTitle;
  final bool isChecked;

  const GroceryItem({
    required this.id,
    required this.name,
    required this.amountDisplay,
    required this.aisle,
    this.recipeId,
    this.recipeTitle,
    this.isChecked = false,
  });

  GroceryItem copyWith({
    String? id,
    String? name,
    String? amountDisplay,
    String? aisle,
    String? recipeId,
    String? recipeTitle,
    bool? isChecked,
  }) {
    return GroceryItem(
      id: id ?? this.id,
      name: name ?? this.name,
      amountDisplay: amountDisplay ?? this.amountDisplay,
      aisle: aisle ?? this.aisle,
      recipeId: recipeId ?? this.recipeId,
      recipeTitle: recipeTitle ?? this.recipeTitle,
      isChecked: isChecked ?? this.isChecked,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'amountDisplay': amountDisplay,
        'aisle': aisle,
        'recipeId': recipeId,
        'recipeTitle': recipeTitle,
        'isChecked': isChecked,
      };

  factory GroceryItem.fromJson(Map<String, dynamic> json) {
    return GroceryItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      amountDisplay: (json['amountDisplay'] ?? '').toString(),
      aisle: (json['aisle'] ?? 'Pantry').toString(),
      recipeId: json['recipeId']?.toString(),
      recipeTitle: json['recipeTitle']?.toString(),
      isChecked: json['isChecked'] == true,
    );
  }
}
