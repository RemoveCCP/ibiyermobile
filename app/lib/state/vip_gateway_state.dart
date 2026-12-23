// VIP 网关: the active engine's connector and the gateway-owned rows it reads
// back. Only public model metadata comes from the engine snapshot; the API
// key never travels back from the credential store to this layer.

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_state.dart';
import 'providers_state.dart';

/// The active engine's VIP gateway connector; null while no engine is connected.
final vipGatewayConnectorProvider = Provider<VipGatewayConnector?>((ref) {
  final client = ref.watch(activeConnectionProvider.select((c) => c.value?.client));
  return client == null ? null : VipGatewayConnector(client);
});

/// The gateway-owned rows of [snapshot], in the engine's order.
List<CustomProvider> vipGatewayProviders(ProvidersSnapshot? snapshot) => [
  for (final provider in snapshot?.providers ?? const <CustomProvider>[])
    if (isVipGatewayRouteId(provider.id)) provider,
];

/// The origin recorded by the engine's gateway rows: the primary route stores
/// `{origin}/v1`, the Messages route stores `{origin}`.
String? vipGatewayOriginOf(Iterable<CustomProvider> providers) {
  for (final provider in providers) {
    if (!isVipGatewayRouteId(provider.id)) continue;
    final base = provider.baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty) continue;
    return base.endsWith('/v1') ? base.substring(0, base.length - 3) : base;
  }
  return null;
}
