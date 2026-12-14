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
  });
  final LatLngPoint point;
  final Color color;
  final IconData icon;
  final String? label;
}

/// OpenStreetMap map (free, no key needed) with pins.
class AlBabMap extends StatelessWidget {
  const AlBabMap({
    super.key,
    required this.center,
    this.pins = const [],
    this.zoom = 13,
    this.controller,
  });
  final LatLngPoint center;
  final List<MapPin> pins;
  final double zoom;
  final MapController? controller;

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
        MarkerLayer(
          markers: [
            for (final p in pins)
              Marker(
                point: toLatLng(p.point),
                width: 120,
                height: 64,
                alignment: Alignment.topCenter,
                child: Tooltip(
                  message: p.label ?? '',
                  triggerMode: TooltipTriggerMode.tap,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (p.label != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          color: Colors.white.withValues(alpha: 0.85),
                          child: Text(
                            p.label!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      Icon(p.icon, color: p.color, size: 32),
                    ],
                  ),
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
