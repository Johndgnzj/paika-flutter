enum ManagedFeature {
  playerManagement('玩家管理'),
  statistics('歷程統計');

  const ManagedFeature(this.label);
  final String label;
}

/// Additive configuration; game/player documents retain their previous format.
/// Missing server config means legacy behavior. Unknown/invalid config is closed.
class FeatureAccess {
  const FeatureAccess.loading() : mode = 'unavailable', _features = const {};

  const FeatureAccess.legacy() : mode = 'legacy', _features = const {};

  const FeatureAccess.enforced(Map<ManagedFeature, bool> features)
    : mode = 'enforced',
      _features = features;

  final String mode;
  final Map<ManagedFeature, bool> _features;
  bool get isLegacy => mode == 'legacy';
  bool allows(ManagedFeature feature) => isLegacy || _features[feature] == true;

  static FeatureAccess fromDocuments({
    required Map<String, dynamic>? config,
    required Map<String, dynamic>? entitlement,
  }) {
    if (config == null) return const FeatureAccess.legacy();
    if (config['schemaVersion'] != 1) return const FeatureAccess.loading();
    if (config['mode'] == 'legacy') return const FeatureAccess.legacy();
    if (config['mode'] != 'enforced') return const FeatureAccess.loading();
    final global = config['features'];
    final personal = entitlement?['features'];
    if ((global != null && global is! Map) ||
        (personal != null && personal is! Map)) {
      return const FeatureAccess.loading();
    }
    final pro = entitlement?['active'] == true;
    final revoked = entitlement?['revoked'] == true;
    return FeatureAccess.enforced({
      for (final feature in ManagedFeature.values)
        feature:
            !revoked &&
            (global is! Map ||
                !global.containsKey(feature.name) ||
                global[feature.name] == true) &&
            (personal is Map && personal.containsKey(feature.name)
                ? personal[feature.name] == true
                : pro),
    });
  }
}
