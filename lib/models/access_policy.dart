/// Local guest data has its own namespace and is never uploaded implicitly.
class AccessPolicy {
  static const guestAccountId = '__paika_local_guest__';

  static bool isGuest(String? accountId) => accountId == guestAccountId;

  static bool canManagePlayers({
    required String? accountId,
    required bool pro,
  }) => accountId != null && !isGuest(accountId) && pro;
}
