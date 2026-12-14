import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';

/// Center of Baghdad, used when GPS is not available.
const baghdadCenter = LatLngPoint(33.3152, 44.3661);

/// Current GPS position, asking for permission if needed. Null if denied.
Future<LatLngPoint?> currentPosition() async {
  if (!await Geolocator.isLocationServiceEnabled()) return null;
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
  if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
  final p = await Geolocator.getCurrentPosition();
  return LatLngPoint(p.latitude, p.longitude);
}

LatLng toLatLng(LatLngPoint p) => LatLng(p.lat, p.lng);

/// Opens Google Maps directions to [p].
Future<void> openDirections(LatLngPoint p) => launchUrl(
      Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lng}'),
      mode: LaunchMode.externalApplication,
    );

Future<void> callPhone(String phone) => launchUrl(Uri.parse('tel:$phone'));

/// Full-screen map; the user moves the map under a fixed pin and confirms.
class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({super.key, this.initial, this.title = 'حدد الموقع على الخريطة'});
  final LatLngPoint? initial;
  final String title;

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  late LatLngPoint _center = widget.initial ?? baghdadCenter;
  GoogleMapController? _map;

  @override
  void initState() {
    super.initState();
    if (widget.initial == null) {
      currentPosition().then((p) {
        if (p == null || !mounted) return;
        setState(() => _center = p);
        _map?.moveCamera(CameraUpdate.newLatLng(toLatLng(p)));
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
          GoogleMap(
            initialCameraPosition: CameraPosition(target: toLatLng(_center), zoom: 15),
            myLocationEnabled: true,
            onMapCreated: (c) => _map = c,
            onCameraMove: (pos) => _center = LatLngPoint(pos.target.latitude, pos.target.longitude),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 36),
            child: Icon(Icons.location_pin, size: 48, color: Colors.red),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, _center),
              child: const Text('تأكيد الموقع'),
            ),
          ),
        ],
      ),
    );
  }
}
