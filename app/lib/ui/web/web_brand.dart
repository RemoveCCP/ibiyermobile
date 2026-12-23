// The Ibiyer Harness identity put on the official DSH Web page the app embeds
// (web_view_page.dart). Ibiyer's desktop build of the same frontend loads the
// ui-brand-ibiyer client plugin: the sidebar brand mark and name, the empty-
// conversation hero mark, the page title and the copy all say Ibiyer. The
// phone app's engine has the stock client, so the same identity is injected
// from the bundled logo (a data URI: no request, no server change) and
// assets/web/dsh_web_brand.js, which also follows React rerenders and routes.

import 'dart:convert';

/// What the injected page calls Ibiyer.
abstract final class WebBrand {
  /// Brand name shown beside the sidebar mark, as on Ibiyer Harness desktop
  /// (`sidebar.brand.name` / `Ibiyer办公`).
  static const name = 'Ibiyer办公';

  /// The page title (`DSH_CLIENT_TITLE` on Ibiyer desktop).
  static const title = 'Ibiyer办公';

  /// The stock frontend's product name, replaced wherever it is visible.
  static const stockName = 'DeepSeek Harness';

  /// The brand logo Ibiyer's desktop build serves as /ibiyer-logo.png: the
  /// sidebar/hero mark here, like the `ui-brand-ibiyer` occupants there.
  static const logoAsset = 'assets/brand/ibiyer-logo.png';

  /// The page script; reads `window.__dshAppBranding` (see [script]).
  static const scriptAsset = 'assets/web/dsh_web_brand.js';

  /// [png] as the data URI handed to the page's `<img src>` (WebView-safe:
  /// the logo is already bundled in the Flutter asset bundle).
  static String logoDataUri(List<int> png) => 'data:image/png;base64,${base64Encode(png)}';

  /// [logo]'s configuration followed by [script]. The config goes first so a
  /// second injection on the same page is idempotent (`window.__dshAppBrand`).
  static String script({required String script, required String logo}) => [
    'window.__dshAppBranding=${jsonEncode({'logo': logo, 'name': name, 'title': title, 'from': stockName})};',
    script,
  ].join('\n');
}
