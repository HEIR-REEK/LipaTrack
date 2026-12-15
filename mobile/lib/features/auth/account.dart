class Account {
  const Account({
    required this.userName,
    required this.role,
    required this.businessName,
    required this.location,
    required this.category,
  });

  final String userName;
  final String role;
  final String businessName;
  final String location;
  final String category;

  bool get isManager => role == 'Owner' || role == 'Manager';
  bool get isStorekeeper => role == 'Storekeeper';
  bool get canSell => role == 'Owner' || role == 'Manager' || role == 'Cashier';
  bool get canManageStock =>
      role == 'Owner' || role == 'Manager' || role == 'Storekeeper';
  bool get canManageLending => role == 'Owner' || role == 'Manager';
  bool get canViewReports => role == 'Owner' || role == 'Manager';
  bool get canViewNotifications => role.isNotEmpty;

  factory Account.fromJson(Map<String, dynamic> json) {
    final current = json['current'];
    String field(String key) =>
        current is Map && current[key] is String ? current[key] as String : '';
    return Account(
      userName: json['user'] is String ? json['user'] as String : 'Account',
      role: json['role'] is String ? json['role'] as String : '',
      businessName: field('name'),
      location: field('location'),
      category: field('category'),
    );
  }
}
