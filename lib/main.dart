import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MaterialApp(home: GoggleTrack(), debugShowCheckedModeBanner: false));

class GoggleTrack extends StatefulWidget {
  const GoggleTrack({super.key});
  @override
  State<GoggleTrack> createState() => _GoggleTrackState();
}

class _GoggleTrackState extends State<GoggleTrack> {
  // --- VARIABLES ---
  LatLng? esp32Pos;
  LatLng? myPos;
  bool isOnline = false;
  String status = "Connecting...";
  String ip = "10.242.115.59";
  String distanceText = "Calculating distance...";
  final List<LatLng> path = [];
  Timer? timer;

  // NEW: Controls the map movement
  final MapController mapController = MapController();
  bool _hasZoomedIn = false; // Prevents the map from jumping constantly

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  @override
  void dispose() {
    timer?.cancel(); // Stops background battery drain
    super.dispose();
  }

  void _initApp() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      ip = prefs.getString('saved_ip') ?? "10.242.115.59";
    });

    // IMPROVED: High accuracy settings for faster location fix
    LocationSettings locationSettings = const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 2,
    );

    LocationPermission permission = await Geolocator.requestPermission();
    if (permission != LocationPermission.denied) {
      Geolocator.getPositionStream(locationSettings: locationSettings).listen((p) {
        if (!mounted) return;
        setState(() {
          myPos = LatLng(p.latitude, p.longitude);
          _calculateDistance();

          // AUTO-ZOOM: Move to phone location if ESP32 isn't found yet
          if (!_hasZoomedIn && esp32Pos == null) {
            _zoomTo(myPos!);
            _hasZoomedIn = true;
          }
        });
      });
    }

    timer = Timer.periodic(const Duration(seconds: 3), (t) => _getData());
  }

  // NEW: Function to move the camera
  void _zoomTo(LatLng position) {
    mapController.move(position, 16.5); // 16.5 is a good street-level zoom
  }

  void _calculateDistance() {
    if (myPos != null && esp32Pos != null) {
      double distanceInMeters = Geolocator.distanceBetween(
        myPos!.latitude, myPos!.longitude,
        esp32Pos!.latitude, esp32Pos!.longitude,
      );
      setState(() {
        distanceText = "${distanceInMeters.toStringAsFixed(1)} meters away";
      });
    }
  }

  Future<void> _getData() async {
    try {
      String cleanIp = ip.trim().replaceAll("http://", "").replaceAll("/", "");
      final url = Uri.parse("http://$cleanIp/");

      final response = await http.get(url).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final data = json.decode(response.body);

        if (data != null && data is Map && data.containsKey('latitude')) {
          setState(() {
            isOnline = true;
            esp32Pos = LatLng(
                double.parse(data['latitude'].toString()),
                double.parse(data['longitude'].toString())
            );

            if (path.isEmpty || path.last != esp32Pos) {
              path.add(esp32Pos!);
            }
            status = "Live Tracking";
            _calculateDistance();

            // AUTO-ZOOM: Move to ESP32 location when first detected
            if (!_hasZoomedIn || path.length == 1) {
              _zoomTo(esp32Pos!);
              _hasZoomedIn = true;
            }
          });
        } else {
          setState(() {
            isOnline = true;
            status = "Connected (No GPS Fix)";
          });
        }
      }
    } catch (e) {
      debugPrint("Syncing...");
      setState(() {
        isOnline = false;
        status = "Offline (Reconnecting)";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("GoggleTrack Live"),
        backgroundColor: Colors.orange,
        actions: [
          // Button to manually re-center on the ESP32 if you get lost
          IconButton(
              icon: const Icon(Icons.my_location),
              onPressed: () {
                if (esp32Pos != null) _zoomTo(esp32Pos!);
              }
          ),
          IconButton(icon: const Icon(Icons.settings), onPressed: _showSettings),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: FlutterMap(
              mapController: mapController, // Connects the controller
              options: const MapOptions(
                initialCenter: LatLng(20.5937, 78.9629), // Start at India
                initialZoom: 5,
              ),
              children: [
                TileLayer(urlTemplate: "https://tile.openstreetmap.org/{z}/{x}/{y}.png"),
                if (path.isNotEmpty)
                  PolylineLayer(polylines: [
                    Polyline(points: path, color: Colors.orange, strokeWidth: 4),
                  ]),
                MarkerLayer(markers: [
                  if (esp32Pos != null)
                    Marker(point: esp32Pos!, width: 50, height: 50, child: const Icon(Icons.location_on, color: Colors.red, size: 45)),
                  if (myPos != null)
                    Marker(point: myPos!, width: 50, height: 50, child: const Icon(Icons.person_pin_circle, color: Colors.blue, size: 35)),
                ]),
              ],
            ),
          ),
          _statusPanel(),
        ],
      ),
    );
  }

  Widget _statusPanel() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, -2))],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(status, style: TextStyle(color: isOnline ? Colors.green : Colors.red, fontWeight: FontWeight.bold, fontSize: 16)),
            Text(distanceText, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14)),
            Text("ESP32 IP: $ip", style: const TextStyle(color: Colors.grey, fontSize: 11)),
          ]),
          const Icon(Icons.navigation, color: Colors.orange, size: 30),
        ],
      ),
    );
  }

  void _showSettings() {
    final controller = TextEditingController(text: ip);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Device Settings"),
        content: TextField(controller: controller, decoration: const InputDecoration(labelText: "ESP32 IP Address")),
        actions: [
          TextButton(onPressed: () async {
            final p = await SharedPreferences.getInstance();
            await p.setString('saved_ip', controller.text);
            setState(() => ip = controller.text);
            Navigator.pop(context);
          }, child: const Text("Save")),
        ],
      ),
    );
  }
}