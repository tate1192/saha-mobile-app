/// Wire models for the `field_operation_mobile` API (`/api/mobile/v1`).
class ApiUser {
  const ApiUser({
    required this.id,
    required this.name,
    required this.login,
    this.employeeId,
    this.role = 'worker',
  });

  final int id;
  final String name;
  final String login;
  final int? employeeId;
  final String role;

  factory ApiUser.fromJson(Map<String, dynamic> json) {
    return ApiUser(
      id: json['id'] as int? ?? 0,
      name: json['name'] as String? ?? '',
      login: json['login'] as String? ?? '',
      employeeId: json['employee_id'] as int?,
      role: json['role'] as String? ?? 'worker',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'login': login,
    'employee_id': employeeId,
    'role': role,
  };
}

class Session {
  const Session({
    required this.baseUrl,
    required this.accessToken,
    required this.refreshToken,
    required this.user,
    this.database = '',
  });

  final String baseUrl;
  final String accessToken;
  final String refreshToken;
  final ApiUser user;

  /// Odoo database the session was opened on (`X-Odoo-Database`). Empty when
  /// the server runs a single database and picks it itself.
  final String database;

  factory Session.fromJson(
    String baseUrl,
    Map<String, dynamic> json, {
    String database = '',
  }) {
    return Session(
      baseUrl: baseUrl,
      database: database,
      accessToken: json['access_token'] as String? ?? '',
      refreshToken: json['refresh_token'] as String? ?? '',
      user: ApiUser.fromJson(
        (json['user'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'base_url': baseUrl,
    'database': database,
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'user': user.toJson(),
  };

  factory Session.fromStored(Map<String, dynamic> json) {
    return Session.fromJson(
      json['base_url'] as String? ?? '',
      json,
      database: json['database'] as String? ?? '',
    );
  }
}

class JobCustomer {
  const JobCustomer({
    required this.name,
    required this.phone,
    required this.address,
  });

  final String name;
  final String phone;
  final String address;

  factory JobCustomer.fromJson(Map<String, dynamic> json) {
    return JobCustomer(
      name: json['name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      address: json['address'] as String? ?? '',
    );
  }
}

class Job {
  const Job({
    required this.id,
    required this.reference,
    required this.subject,
    required this.status,
    this.start,
    this.end,
    this.customer,
    this.teamName,
    this.description = '',
    this.solution = '',
    this.serviceType = '',
    this.signed = false,
  });

  final int id;
  final String reference;
  final String subject;
  final String status;
  final DateTime? start;
  final DateTime? end;
  final JobCustomer? customer;
  final String? teamName;

  /// Only the detail endpoint sends these; the list leaves them empty.
  final String description;
  final String solution;
  final String serviceType;
  final bool signed;

  factory Job.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'] as Map?;
    final team = json['team'] as Map?;
    return Job(
      id: json['id'] as int? ?? 0,
      reference: json['reference'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      status: json['status'] as String? ?? 'draft',
      start: DateTime.tryParse(json['start'] as String? ?? '')?.toLocal(),
      end: DateTime.tryParse(json['end'] as String? ?? '')?.toLocal(),
      customer: customer == null
          ? null
          : JobCustomer.fromJson(customer.cast<String, dynamic>()),
      teamName: team == null ? null : team['name'] as String?,
      description: json['description'] as String? ?? '',
      solution: json['solution'] as String? ?? '',
      serviceType: json['type'] as String? ?? '',
      signed: json['signed'] as bool? ?? false,
    );
  }

  Job copyWith({String? status}) {
    return Job(
      id: id,
      reference: reference,
      subject: subject,
      status: status ?? this.status,
      start: start,
      end: end,
      customer: customer,
      teamName: teamName,
      description: description,
      solution: solution,
      serviceType: serviceType,
      signed: signed,
    );
  }

  bool get isClosed => status == 'done' || status == 'cancel';
}

class JobPage {
  const JobPage({
    required this.jobs,
    required this.total,
    required this.hasMore,
  });

  final List<Job> jobs;
  final int total;
  final bool hasMore;

  factory JobPage.fromJson(Map<String, dynamic> json) {
    final pagination =
        (json['pagination'] as Map?)?.cast<String, dynamic>() ?? const {};
    final jobs = (json['jobs'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Job.fromJson(item.cast<String, dynamic>()))
        .toList();
    return JobPage(
      jobs: jobs,
      total: pagination['total'] as int? ?? jobs.length,
      hasMore: pagination['has_more'] as bool? ?? false,
    );
  }
}
