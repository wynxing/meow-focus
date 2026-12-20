// Generated from actual RGBA alpha channels of v2 cat sprites and occluders.
// Regenerate when sprite artwork changes.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

/// Compact 64×64 alpha silhouette bitmask for pixel-accurate hit testing
/// without async `ui.Image.toByteData` stalls.
class CatAlphaMask {
  CatAlphaMask._(this._bits);

  static const int gridSize = 64;

  final Uint8List _bits;

  static CatAlphaMask fromBase64(String encoded) =>
      CatAlphaMask._(base64Decode(encoded));

  /// Returns `true` if normalized coordinate [uv] falls on opaque artwork.
  bool isOpaqueAt(Offset uv) {
    if (uv.dx < 0 || uv.dx >= 1 || uv.dy < 0 || uv.dy >= 1) return false;
    final gx = (uv.dx * gridSize).floor().clamp(0, gridSize - 1);
    final gy = (uv.dy * gridSize).floor().clamp(0, gridSize - 1);
    final idx = gy * gridSize + gx;
    return (_bits[idx >> 3] & (1 << (idx & 7))) != 0;
  }

  /// Raw bit check for tests and diagnostics.
  bool isCellOpaque(int gx, int gy) {
    if (gx < 0 || gx >= gridSize || gy < 0 || gy >= gridSize) return false;
    final idx = gy * gridSize + gx;
    return (_bits[idx >> 3] & (1 << (idx & 7))) != 0;
  }
}

/// Precomputed 64×64 silhouette masks for all 10 v2 cat sprites and the
/// foreground sunflower bed petals.
class CatSoftMeshMasks {
  const CatSoftMeshMasks._();

  static final Map<String, CatAlphaMask> _cache = <String, CatAlphaMask>{};

  static const Map<String, String> _encoded = <String, String>{
    'orange_home': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGAAADAAAAAA8AwAMAAACAHwDgBwAAAIA/APAHAAAAgH8A+AcAAACA/wD8BwAAAID///8DAAAAgP///wMAAACA////AwAAAID///8DAAAAgP///wMAAAAA////AwAAAAD///8BAAAAAP///wEAAAAA////AwAAAID///8DAAAAgP///wcAAACA////BwAAAID///8HAAAAgP///wcAAACA////9z8AAID//////wEAgP//////BwAA//////8PAID//////x8AAP//////PwCA//////9/AID///////8AgP///////wHA////////AcD///////8D4P///////wPg////////B+D///////8H4P///////w/g////////D/D///////8P8P///////x/w////////H/j///////8f+P///////x/4////////H/z///////8//P///////z/8////////P/z///////9//P///////z/8////////P/z///////8/+P///////x/4////////D/D///////8D4P///////wCA/////38AAAD+//8AAAAAAPjvDwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'calico_home': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAHAIADAAAAAB8AwAcAAACAPwDgBwAAAIB/APAHAAAAgH8A+AcAAACA/wD8BwAAAID///8HAAAAgP///wcAAACA////AwAAAID///8DAAAAgP///wMAAAAA////AwAAAAD///8DAAAAAP///wMAAAAA////AwAAAID///8DAAAAgP///wMAAACA////BwAAAID///8HAAAAgP///wMAAACA/////z8AAID//////wEAgP//////BwAA//////8PAID//////x8AAP//////PwCA//////9/AID///////8AgP///////wHA////////AcD///////8D4P///////wPg////////B+D///////8P4P///////w/g////////D/D///////8f8P///////x/w////////H/j///////8f+P///////z/4////////P/z///////8//P///////z/8////////f/z///////9//P///////3/8////////P/z///////8//P///////x/4////////D/D///////8D4P///////wHA//////8HAAD+/38AAAAAAPj/HwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'ragdoll_home': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIAHAIAHAAAAgB8AwAcAAACAPwDgBwAAAIB/APAHAAAAgP8A+AcAAACA////BwAAAID///8HAAAAgP///wcAAAAA////BwAAAID///8LAAAAAP///wcAAACA////BwAAAID///8HAAAAgP///wcAAACA////DwAAAMD///8PAAAAwP///w8AAADA////HwAAAOD///8/AAAA4P///58fAADg//////8AAOD//////wEA4P//////BwDg//////8PAOj//////z8A4P//////fwDg////////AOD///////8B0P///////wHg////////A/D///////8D+P///////wf4////////D/j///////8P+P///////w/w////////H/D///////8f8P///////x/4////////H/z///////8f+P///////x/8////////P/z///////8//P///////z/8////////P/z///////8/+P///////z/4////////P/j///////8//P///////z/4////////H/D///////8f4P///////w/A////////BwD///////8BAPj/D/9/AAAAAIABAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'siamese_home': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACABwCAAwAAAMAPAMAHAAAAwB8A4AcAAADAPwDwBwAAAMA/APgHAAAAwH8A/AcAAADA/wD+BwAAAMD///8HAAAAwP///wMAAADA////AwAAAID///8DAAAAgP///wEAAACA////AQAAAID///8BAAAAgP///wEAAAAA////AQAAAAD///8BAAAAAP///wEAAAAA////AQAAAAD///8BAAAAAP///4EBAAAA/////T8AAAD//////wEAAP7/////AwCA//////8PAED+/////x8AAP//////PwBA/v////9/AAD///////8AgP///////wCA////////AYD///////8BgP///////wPA////////B8D///////8H4P///////wfg////////D+D///////8P4P///////w/w////////D/D///////8P8P///////x/4////////P/j///////8//P///////3/8////////f/z///////9//P///////3/8////////f/z///////9/+P///////z/4////////H/D///////8P4P///////wPA////////AAD//////wAAAPz//wAAAAAA+PEHAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'british_shorthair_home': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGAAADAAAAAA8AwAMAAACAHwDgBwAAAIA/APAHAAAAgH8A+AcAAACA////BwAAAID///8HAAAAgP///wMAAACA////AwAAAAD///8DAAAAAP///wMAAAAA////AwAAAAD///8DAAAAgP///wMAAACA////BwAAAMD///8HAAAAwP///w8AAADA////DwAAAMD///8PAAAAwP///88PAADA//////8AAID//////wMAgP//////DwCA//////8fAAD//////z8AgP//////fwCA////////AID///////8BwP///////wHA////////A+D///////8H4P///////wfg////////D+D///////8P8P///////w/w////////H/D///////8f8P///////x/w////////H/j///////8f+P///////x/4////////H/j///////8//P///////z/8////////P/z///////9//P///////3/8////////f/z///////8//P///////z/4////////H/D///////8f4P///////wfA////////AwD////z/z8AAPz/HwAAAAAAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'orange_study': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABgAAAAAADgAHAAAAAAAegAcAAAAAAD7ABwAAAAAA/v8HAAAAAAD+/wcAAAAAAP7/BwAAAAAA/v8HAAAAAAD+/wcAAAAAAP7/BwAAAAAA/v8HAAAAAAD+/w8AAAAAAP7/DwAAAAAA/v8HAAAAAAD+/wfw/wEAAP7/H/7/BwAA/P////8PAAD+/////x8AAPz/////PwAA/f////9/AAD+//////8AAP7//////wEA/v//////AQD+//////8DAP7//////wcA/v//////DwD+//////8fAP7//////x8A/v//////PwD///////8/AP///////3+A////////f4D///////9/wP///////3/w////////P/z//////78//P//A8AfwD/+/x8AAADwH/z/AQAAAP4fAHwAAADg/w8AAAAAAPD/BwAAAAAA+P8BAAAAAAD8/wAAAAAAAPgfAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'calico_study': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQABgAAAAAADgAHAAAAAAAegAcAAAAAAD7ABwAAAAAAfuAHAAAAAAD+/wcAAAAAAP7/BwAAAAAA/v8HAAAAAAD+/wcAAAAAAP7/BwAAAAAA/v8HAAAAAAD+/wcAAAAAAP7/BwAAAAAA/v8HAAAAAAD+/wfw/wEAAP7/J/7/BwAA/P/H//8PAAD+/////x8AgPz/////fwAA/P//////AAD+//////8BAP7//////wEA/v//////AwD+//////8DAP7//////wcA/v//////DwD+//////8PAP7//////x8A////////PwD///////8/gP///////3+A////////f8D///////9/wP///////3/g////////f/z//////78//v//B8B/wD/+/x8AAADwH/z/AQAAAP8PAH4AAADw/w8AAAAAAPj/AwAAAAAA/P8BAAAAAAD+fwAAAAAAAPwPAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'ragdoll_study': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAYAAAAAAA4ABwAAAAAAHoAHAAAAAAA+wAcAAAAAAP7/BwAAAAAA/v8PAAAAAAD+/wcAAAAAAP7/BwAAAAAA/v8PAAAAAAD+/w8AAAAAAP//HwAAAAAA//8fAAAAAAD//z8AAAAAgP//fwAAAAAA//8/AAAAAID//3/8fwAAgP//////AwCA//////8PAAD//////x8AQP//////PwCA//////9/AED//////38AAP///////wGA////////AYD///////8DgP///////weA////////DwD///////8fgP///////z+A////////H4D///////8fgP///////z/A////////P8D///////8/wP///////z/g////////f/j///////9//P////Mf/D/8//8BAAD/P/z/BwAA4P8f+P4AAAD4/x8AAAAAAPz/DwAAAAAA/v8PAAAAAAD//wcAAAAAAP//AQAAAAAA/38AAAAAAAD+PwAAAAAAAPgHAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'siamese_study': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQADgAAAAAAHgAPAAAAAAA+gA8AAAAAAH7ADwAAAAAA/uAPAAAAAAD+/w8AAAAAAP7/DwAAAAAA/v8HAAAAAAD8/wcAAAAAAPz/BwAAAAAA/P8HAAAAAAD8/wcAAAAAAPj/BwAAAAAA+P8DAAAAAAD4/wPgHwAAAPj/E/z/AQAA8v+L//8HAAD2/////wcAAPz/////HwAA+P////8/AAD8/////38AAPz/////fwAA/P//////AAD+//////8BAP7//////wEA/P//////AwD8//////8HAPz//////w8A/v//////HwD+//////8fAP///////z8A////////P4D///////9/wP///////37A//////9/fPj//////z98/P//AfAfAD78/x8AAAAAP/z/AQAAAIAfIH4AAAAA/h8AAAAAAPj/BwAAAAAA/P8DAAAAAAD+/wAAAAAAAP8/AAAAAAAADwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'british_shorthair_study': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAOAAAAAAAeAA8AAAAAAD6AHwAAAAAA/v8fAAAAAAD+/x8AAAAAAP7/HwAAAAAA/v8PAAAAAAD+/w8AAAAAAP7/DwAAAAAA/v8fAAAAAAD+/x8AAAAAAP7/HwAAAAAA//8fAAAAAAD+/x8AAAAAAP7/H/j/AAAA/v////8DAAD//////wcAAP7/////HwAA/f////8/AAD8/////38AAP7/////fwAA/v//////AAD+//////8BAP7//////wEA/v//////AwD+//////8HAP7//////w8A/v//////HwD+//////8fAP///////z+A////////P8D///////8/wP///////z/w////////P/j///////8//P////n/xz/8//8AAADwP/z/BwAAAPwfAP4AAACA/x8AAAAAAOD/DwAAAAAA+P8HAAAAAAD4/wMAAAAAAPj/AQAAAAAA8D8AAAAAAADgDwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'sunflower_bed_front': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMADAADABwAA8A8AAPAfAAD4HwAA/D8AAPx/AAD+fwAA/v8AAP9/AAD//4GH//8AAP//+////wAA////////AYD///////8BgP///////wGA////////AYD///////8DgP///////wGA////////AYD///////8BAP///////wAA//////9/AAD+/////38AAPz/////HwAA+P////8fAADw/////wcAAMD/////AAAAAJz//wMAAAAAAP7/AAAAAAAA+D8AAAA=',
  };

  static CatAlphaMask forKey(String key) =>
      _cache.putIfAbsent(key, () => CatAlphaMask.fromBase64(_encoded[key]!));

  static CatAlphaMask forCat(String breed, {required bool study}) {
    const breeds = {'orange', 'ragdoll', 'calico', 'siamese', 'british_shorthair'};
    final normalized = breeds.contains(breed) ? breed : 'orange';
    return forKey('${normalized}_${study ? 'study' : 'home'}');
  }

  static CatAlphaMask get sunflowerBedFront => forKey('sunflower_bed_front');
}
