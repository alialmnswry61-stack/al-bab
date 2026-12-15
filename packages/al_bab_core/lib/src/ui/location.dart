import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';

/// Center of Najaf (launch city), used when GPS is not available.
const defaultCenter = LatLngPoint(31.9961, 44.3147);

/// Current GPS position, asking for permission if needed. Null if denied.
Future<LatLngPoint?> currentPosition() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return null;
    }
    final p = await Geolocator.getCurrentPosition();
    return LatLngPoint(p.latitude, p.longitude);
  } catch (_) {
    return null;
  }
}

/// Live GPS position, a new value every [distanceM] meters of movement.
/// Ask for permission first with [currentPosition]. With [keepInBackground]
/// (Android) a notification keeps the position coming while another app,
/// such as Google Maps, is on screen.
Stream<LatLngPoint> positionStream({
  int distanceM = 10,
  bool keepInBackground = false,
  String notificationTitle = 'QWK',
  String notificationText = 'التطبيق يعمل',
}) => Geolocator.getPositionStream(
  locationSettings:
      keepInBackground && defaultTargetPlatform == TargetPlatform.android
      ? AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceM,
          foregroundNotificationConfig: ForegroundNotificationConfig(
            notificationTitle: notificationTitle,
            notificationText: notificationText,
            notificationChannelName: 'حالة الاتصال',
            enableWakeLock: true,
          ),
        )
      : LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceM,
        ),
).map((p) => LatLngPoint(p.latitude, p.longitude));

LatLng toLatLng(LatLngPoint p) => LatLng(p.lat, p.lng);

/// Opens Google Maps (app or site) with directions to [p].
Future<void> openDirections(LatLngPoint p) => launchUrl(
  Uri.parse(
    'https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lng}',
  ),
  mode: LaunchMode.externalApplication,
);

Future<void> callPhone(String phone) => launchUrl(Uri.parse('tel:$phone'));

/// Opens WhatsApp to share [text] with a contact the user picks.
Future<bool> shareOnWhatsApp(String text) => launchUrl(
  Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}'),
  mode: LaunchMode.externalApplication,
);

/// A pin on [AlBabMap].
class MapPin {
  const MapPin(
    this.point, {
    this.color = Colors.red,
    this.icon = Icons.location_pin,
    this.label,
    this.onTap,
  });
  final LatLngPoint point;
  final Color color;
  final IconData icon;
  final String? label;

  /// When set, tapping the pin calls this instead of showing the label.
  final VoidCallback? onTap;
}

/// OpenStreetMap map (free, no key needed) with pins.
class AlBabMap extends StatelessWidget {
  const AlBabMap({
    super.key,
    required this.center,
    this.pins = const [],
    this.zoom = 13,
    this.controller,
    this.lines = const [],
  });
  final LatLngPoint center;
  final List<MapPin> pins;
  final double zoom;
  final MapController? controller;

  /// Routes drawn on the map (for example a courier's trail).
  final List<List<LatLngPoint>> lines;

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: controller,
      options: MapOptions(initialCenter: toLatLng(center), initialZoom: zoom),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'iq.albab.app',
        ),
        if (lines.isNotEmpty)
          PolylineLayer(
            polylines: [
              for (final line in lines)
                Polyline(
                  points: [for (final p in line) toLatLng(p)],
                  strokeWidth: 5,
                  color: Colors.blue.withValues(alpha: 0.75),
                ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final p in pins)
              Marker(
                point: toLatLng(p.point),
                width: 120,
                height: 64,
                alignment: Alignment.topCenter,
                child: p.onTap != null
                    ? GestureDetector(
                        onTap: p.onTap,
                        child: _PinBody(pin: p),
                      )
                    : Tooltip(
                        message: p.label ?? '',
                        triggerMode: TooltipTriggerMode.tap,
                        child: _PinBody(pin: p),
                      ),
              ),
          ],
        ),
        SimpleAttributionLayer(builder: (_) => const Text('© OpenStreetMap')),
      ],
    );
  }
}

/// Full-screen map; the user moves the map under a fixed pin and confirms.
class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({
    super.key,
    this.initial,
    this.title = 'حدد الموقع على الخريطة',
  });
  final LatLngPoint? initial;
  final String title;

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  final _map = MapController();

  @override
  void initState() {
    super.initState();
    if (widget.initial == null) {
      currentPosition().then((p) {
        if (p != null && mounted) _map.move(toLatLng(p), 16);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Stack(
        alignment: Alignment.center,
        children: [
          AlBabMap(
            center: widget.initial ?? defaultCenter,
            zoom: 15,
            controller: _map,
          ),
          const IgnorePointer(
            child: Padding(
              padding: EdgeInsets.only(bottom: 40),
              child: Icon(Icons.location_pin, size: 48, color: Colors.red),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: FilledButton(
              onPressed: () {
                final c = _map.camera.center;
                Navigator.pop(context, LatLngPoint(c.latitude, c.longitude));
              },
              child: const Text('تأكيد الموقع'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinBody extends StatelessWidget {
  const _PinBody({required this.pin});
  final MapPin pin;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pin.label != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            color: Colors.white.withValues(alpha: 0.85),
            child: Text(
              pin.label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
          ),
        if (pin.icon == Icons.delivery_dining)
          // Couriers are drawn with the QWK rider picture; the bar under it
          // keeps the pin's color (for example free vs. busy in admin).
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/courier_pin.png',
                package: 'al_bab_core',
                height: 34,
                errorBuilder: (_, _, _) =>
                    Icon(pin.icon, color: pin.color, size: 32),
              ),
              Container(
                width: 22,
                height: 4,
                decoration: BoxDecoration(
                  color: pin.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          )
        else
          Icon(pin.icon, color: pin.color, size: 32),
      ],
    );
  }
}
