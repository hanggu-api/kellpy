class User {
  final String id;
  final String name;
  final String? email;
  final String? phone;
  final String? avatarUrl;
  final String role;
  final bool active;
  final DateTime createdAt;
  final bool pushNotificationsEnabled;

  User({
    required this.id,
    required this.name,
    this.email,
    this.phone,
    this.avatarUrl,
    required this.role,
    required this.active,
    required this.createdAt,
    this.pushNotificationsEnabled = true,
  });

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String,
    name: json['name'] as String,
    email: json['email'] as String?,
    phone: json['phone'] as String?,
    avatarUrl: json['avatarUrl'] as String?,
    role: json['role'] as String,
    active: json['active'] == true || json['active'] == 1,
    createdAt: DateTime.parse(json['createdAt'] as String),
    pushNotificationsEnabled: json['pushNotificationsEnabled'] != false
        && json['pushNotificationsEnabled'] != 0,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'phone': phone,
    'avatarUrl': avatarUrl,
    'role': role,
    'active': active,
    'createdAt': createdAt.toIso8601String(),
    'pushNotificationsEnabled': pushNotificationsEnabled,
  };
}
