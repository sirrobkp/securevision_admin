/// IMPORTANT: Firestore stores a subscription's tier as this enum's INDEX
/// (see toJson/fromJson), so the order below must NEVER change and values
/// must never be inserted or removed — that would silently change what every
/// existing subscription means. Plans are therefore repurposed in place:
///
///   free        - LEGACY. There is no free plan any more: the app is locked
///                 without an active PAID plan, and an old free record is
///                 treated as "no plan". Kept only so old records still load.
///   basic       - LEGACY. No longer sold; kept only so old records still load.
///   pro         - the PHONE plan:   1 camera,  50,000 TZS / month
///   enterprise  - the DESKTOP plan: 4 cameras, 150,000 TZS / month
///
/// (The enum names are historical; users only ever see the display names.)
enum SubscriptionTier {
  free,
  basic,
  pro,
  enterprise,
}

class SubscriptionModel {
  final String id;
  final String userId;
  final SubscriptionTier tier;
  final int maxCameras;
  final double amount;
  final DateTime purchaseDate;
  final DateTime expiryDate;
  final String status;
  final String paymentMethod;

  /// The only paid plans the app sells, in the order they're shown.
  /// The Upgrade screen and the plan-picker both build their cards from this
  /// list and from the maps below, so prices live in exactly one place.
  static const List<SubscriptionTier> sellablePlans = [
    SubscriptionTier.pro, // Phone
    SubscriptionTier.enterprise, // Desktop
  ];

  // Prices in TZS per month. `basic` is a legacy tier that is no longer sold.
  static const Map<SubscriptionTier, double> tierPrices = {
    SubscriptionTier.free: 0,
    SubscriptionTier.basic: 10000, // legacy, not sold
    SubscriptionTier.pro: 50000, // Phone
    SubscriptionTier.enterprise: 150000, // Desktop
  };

  static const Map<SubscriptionTier, int> tierCameraLimits = {
    SubscriptionTier.free: 1,
    SubscriptionTier.basic: 1, // legacy, not sold
    SubscriptionTier.pro: 1, // Phone: a single camera
    SubscriptionTier.enterprise: 4, // Desktop: up to 4 cameras
  };

  static const Map<SubscriptionTier, bool> tierWhatsAppEnabled = {
    SubscriptionTier.free: false,
    SubscriptionTier.basic: true,
    SubscriptionTier.pro: true,
    SubscriptionTier.enterprise: true,
  };

  static const Map<SubscriptionTier, bool> tierMultiCameraSupport = {
    SubscriptionTier.free: false,
    SubscriptionTier.basic: false,
    SubscriptionTier.pro: false, // Phone: single camera
    SubscriptionTier.enterprise: true, // Desktop: multi-camera
  };

  static const Map<SubscriptionTier, Duration> tierDuration = {
    SubscriptionTier.free: const Duration(days: 365 * 10), // 10 years (essentially forever)
    SubscriptionTier.basic: const Duration(days: 30),
    SubscriptionTier.pro: const Duration(days: 30),
    SubscriptionTier.enterprise: const Duration(days: 30),
  };

  SubscriptionModel({
    required this.id,
    required this.userId,
    required this.tier,
    required this.maxCameras,
    required this.amount,
    required this.purchaseDate,
    required this.expiryDate,
    required this.status,
    required this.paymentMethod,
  });

  // Create from tier
  factory SubscriptionModel.fromTier({
    required String userId,
    required SubscriptionTier tier,
    required String paymentMethod,
  }) {
    final duration = tierDuration[tier] ?? const Duration(days: 30);
    return SubscriptionModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: userId,
      tier: tier,
      maxCameras: tierCameraLimits[tier] ?? 1,
      amount: tierPrices[tier] ?? 0,
      purchaseDate: DateTime.now(),
      expiryDate: DateTime.now().add(duration),
      status: 'active',
      paymentMethod: paymentMethod,
    );
  }

  // Create free subscription for new users
  @Deprecated('There is no free plan any more. New users have no plan until an admin activates a paid one.')
  factory SubscriptionModel.createFree(String userId) {
    return SubscriptionModel.fromTier(
      userId: userId,
      tier: SubscriptionTier.free,
      paymentMethod: 'free',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'tier': tier.index,
    'maxCameras': maxCameras,
    'amount': amount,
    'purchaseDate': purchaseDate.toIso8601String(),
    'expiryDate': expiryDate.toIso8601String(),
    'status': status,
    'paymentMethod': paymentMethod,
  };

  factory SubscriptionModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionModel(
      id: json['id'],
      userId: json['userId'],
      tier: SubscriptionTier.values[json['tier']],
      maxCameras: json['maxCameras'],
      amount: json['amount'],
      purchaseDate: DateTime.parse(json['purchaseDate']),
      expiryDate: DateTime.parse(json['expiryDate']),
      status: json['status'],
      paymentMethod: json['paymentMethod'],
    );
  }

  bool get isValid => expiryDate.isAfter(DateTime.now());

  bool get isFree => tier == SubscriptionTier.free;

  bool get isWhatsAppEnabled => tierWhatsAppEnabled[tier] ?? false;

  bool get isMultiCameraSupported => tierMultiCameraSupport[tier] ?? false;

  String get displayName => nameOf(tier);

  /// The name users see for a tier.
  static String nameOf(SubscriptionTier tier) {
    switch (tier) {
      case SubscriptionTier.free:
        return 'Free';
      case SubscriptionTier.basic:
        return 'Basic'; // legacy
      case SubscriptionTier.pro:
        return 'Phone';
      case SubscriptionTier.enterprise:
        return 'Desktop';
    }
  }

  /// 50000 -> "50,000" (no intl dependency needed).
  static String formatAmount(double amount) {
    final digits = amount.round().toString();
    final out = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  /// "50,000" for a tier — what the plan cards show after "TZS".
  static String priceLabelOf(SubscriptionTier tier) =>
      formatAmount(tierPrices[tier] ?? 0);

  /// How many cameras a tier allows.
  static int camerasOf(SubscriptionTier tier) => tierCameraLimits[tier] ?? 1;

  String get displayPrice {
    if (amount == 0) return 'Free';
    return 'TZS ${amount.toStringAsFixed(0)}';
  }

  bool get canAddMoreCameras {
    return maxCameras > 1;
  }
}

/// Represents a user's claim that they've made a manual bank transfer for a
/// subscription tier. Created by the app when the user taps "I've paid",
/// and resolved (approved/rejected) from the Admin mini app.
enum PaymentRequestStatus { pending, approved, rejected }

class PaymentRequestModel {
  final String id;
  final String userId;
  final String userEmail;
  final SubscriptionTier tier;
  final double amount;
  final String reference;
  final PaymentRequestStatus status;
  final DateTime requestedAt;
  final DateTime? resolvedAt;

  PaymentRequestModel({
    required this.id,
    required this.userId,
    required this.userEmail,
    required this.tier,
    required this.amount,
    required this.reference,
    required this.status,
    required this.requestedAt,
    this.resolvedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'userEmail': userEmail,
    'tier': tier.index,
    'amount': amount,
    'reference': reference,
    'status': status.name,
    'requestedAt': requestedAt.toIso8601String(),
    'resolvedAt': resolvedAt?.toIso8601String(),
  };

  factory PaymentRequestModel.fromJson(Map<String, dynamic> json) {
    return PaymentRequestModel(
      id: json['id'] ?? '',
      userId: json['userId'] ?? '',
      userEmail: json['userEmail'] ?? '',
      tier: SubscriptionTier.values[json['tier'] ?? 0],
      amount: (json['amount'] ?? 0).toDouble(),
      reference: json['reference'] ?? '',
      status: PaymentRequestStatus.values.firstWhere(
        (s) => s.name == json['status'],
        orElse: () => PaymentRequestStatus.pending,
      ),
      requestedAt: json['requestedAt'] is String
          ? DateTime.parse(json['requestedAt'])
          : DateTime.now(),
      resolvedAt: json['resolvedAt'] == null
          ? null
          : (json['resolvedAt'] is String ? DateTime.parse(json['resolvedAt']) : null),
    );
  }
}