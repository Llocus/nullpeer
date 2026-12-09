import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/message_content.dart';
import '../providers/live_location.dart';
import '../services/route_service.dart';
import '../widgets/rich_content.dart' show MapTiles, MapAttribution;

const locationColor = Color(0xFF00E676);

class LocationMapScreen extends ConsumerStatefulWidget {
  const LocationMapScreen({required this.location, this.messageId, super.key});

  final LocationContent location;
  final String? messageId;

  @override
  ConsumerState<LocationMapScreen> createState() => _LocationMapScreenState();
}

class _LocationMapScreenState extends ConsumerState<LocationMapScreen> {
  final _map = MapController();
  final RouteService _routes = RouteService();
  bool _follow = true;
  LatLng? _myPos;
  String? _myError;
  RouteResult? _streetRoute;
  List<Map<String, dynamic>> _places = [];
  int? _selectedPlace;
  RouteResult? _placeRoute;
  bool _loadingRoute = false;

  @override
  void initState() {
    super.initState();
    _updateMyPosition();
    final id = widget.messageId;
    if (id == null) return;
    ref.listenManual(liveMessageProvider(id), (_, next) {
      final content = next?.message.content;
      if (!_follow || content is! LocationContent || !mounted) return;
      _map.move(LatLng(content.latitude, content.longitude), _map.camera.zoom);
    });
  }

  Future<void> _updateMyPosition() async {
    try {
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.best));
      if (!mounted) return;
      setState(() {
        _myPos = LatLng(pos.latitude, pos.longitude);
        _myError = null;
      });
      unawaited(_fetchStreetRoute());
    } catch (e) {
      if (!mounted) return;
      setState(() => _myError = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _fetchStreetRoute() async {
    final myPos = _myPos;
    if (myPos == null) return;
    setState(() => _loadingRoute = true);
    final result = await _routes.fetchRoute(myPos, LatLng(widget.location.latitude, widget.location.longitude));
    if (!mounted) return;
    setState(() {
      _streetRoute = result;
      _loadingRoute = false;
    });
  }

  Future<void> _markPlace(LatLng point) async {
    final name = await showDialog<String>(context: context, builder: (_) => const _PlaceNameDialog());
    if (name == null || name.isEmpty || !mounted) return;
    setState(() {
      _places = [
        ..._places,
        {'name': name, 'lat': point.latitude, 'lng': point.longitude},
      ];
      _selectedPlace = _places.length - 1;
    });
    unawaited(_fetchPlaceRoute());
  }

  void _selectPlace(int? index) {
    setState(() => _selectedPlace = index);
    if (index == null) {
      _placeRoute = null;
      return;
    }
    unawaited(_fetchPlaceRoute());
  }

  Future<void> _fetchPlaceRoute() async {
    final myPos = _myPos;
    final index = _selectedPlace;
    if (myPos == null || index == null) return;
    final place = _places[index];
    final result = await _routes.fetchRoute(myPos, LatLng(place['lat'] as double, place['lng'] as double));
    if (!mounted) return;
    setState(() => _placeRoute = result);
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.messageId;
    final latest = id == null ? null : ref.watch(liveMessageProvider(id))?.message.content;
    final location = latest is LocationContent ? latest : widget.location;
    final point = LatLng(location.latitude, location.longitude);
    final now = DateTime.now();
    final myPos = _myPos;
    final distance = myPos != null ? Distance()(myPos, point) : 0.0;
    final walkTime = distance / 1.4;
    final carTime = distance / 13.9;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.serverBackground,
        title: Text(
          location.label,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        actions: [
          IconButton(
            tooltip: tx(en: 'Copy coordinates', pt: 'Copiar coordenadas', es: 'Copiar coordenadas'),
            icon: const Icon(Icons.copy_rounded),
            onPressed: () => Clipboard.setData(ClipboardData(text: location.coordinates)),
          ),
        ],
      ),
      floatingActionButton: location.liveAt(now) && !_follow
          ? FloatingActionButton.small(
              key: const ValueKey('location_follow'),
              tooltip: tx(en: 'Follow', pt: 'Acompanhar', es: 'Seguir'),
              backgroundColor: locationColor,
              foregroundColor: Colors.black,
              onPressed: () {
                setState(() => _follow = true);
                _map.move(point, _map.camera.zoom);
              },
              child: const Icon(Icons.my_location_rounded),
            )
          : null,
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: point,
              initialZoom: 16,
              minZoom: 3,
              maxZoom: 19,
              onPositionChanged: (camera, gesture) {
                if (gesture && _follow) setState(() => _follow = false);
              },
              onLongPress: (_, point) => _markPlace(point),
              onTap: (_, _) => _selectPlace(null),
            ),
            children: [
              const MapTiles(),
              if (location.accuracy > 0)
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: point,
                      radius: location.accuracy,
                      useRadiusInMeter: true,
                      color: locationColor.withValues(alpha: 0.15),
                      borderColor: locationColor.withValues(alpha: 0.5),
                      borderStrokeWidth: 1,
                    ),
                  ],
                ),
              PolylineLayer(
                polylines: [
                  if (myPos != null && _streetRoute == null)
                    Polyline(
                      points: [myPos, point],
                      strokeWidth: 3,
                      color: locationColor,
                      pattern: StrokePattern.dashed(segments: const [8.0, 6.0]),
                    ),
                  if (_streetRoute != null) Polyline(points: _streetRoute!.points, strokeWidth: 4, color: locationColor),
                  if (_placeRoute != null) Polyline(points: _placeRoute!.points, strokeWidth: 4, color: const Color(0xFFFFC107)),
                ],
              ),
              MarkerLayer(
                markers: [
                  for (var i = 0; i < _places.length; i++)
                    Marker(
                      point: LatLng(_places[i]['lat'] as double, _places[i]['lng'] as double),
                      width: 120,
                      height: 70,
                      alignment: Alignment.topCenter,
                      child: _PlaceMarker(name: _places[i]['name'] as String, selected: _selectedPlace == i),
                    ),
                  if (myPos != null)
                    Marker(
                      point: myPos,
                      width: 24,
                      height: 24,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF2979FF),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                      ),
                    ),
                  Marker(
                    point: point,
                    width: 44,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: const Icon(Icons.location_on_rounded, color: locationColor, size: 44),
                  ),
                ],
              ),
              const MapAttribution(),
            ],
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  Icon(location.live ? Icons.share_location_rounded : Icons.location_on_rounded, color: locationColor),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          location.coordinates,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                        if (_loadingRoute) ...[
                          const SizedBox(height: 4),
                          const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                        ],
                        if (myPos != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            '${_formatDistance(distance)} · ${tx(en: 'walk', pt: 'a pé', es: 'a pie')} ${_formatTime(walkTime)} · ${tx(en: 'car', pt: 'carro', es: 'coche')} ${_formatTime(carTime)}',
                            style: const TextStyle(color: Colors.white54, fontSize: 12),
                          ),
                        ],
                        if (_myError != null) ...[const SizedBox(height: 4), Text(_myError!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDistance(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  String _formatTime(double seconds) {
    if (seconds < 60) return '${seconds.round()} s';
    final minutes = seconds / 60;
    if (minutes < 60) return '${minutes.round()} min';
    final hours = minutes / 60;
    return '${hours.toStringAsFixed(1)} h';
  }
}

class _PlaceMarker extends StatelessWidget {
  const _PlaceMarker({required this.name, required this.selected});

  final String name;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFFFC107) : AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        name,
        style: TextStyle(color: selected ? Colors.black : Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _PlaceNameDialog extends StatefulWidget {
  const _PlaceNameDialog();

  @override
  State<_PlaceNameDialog> createState() => _PlaceNameDialogState();
}

class _PlaceNameDialogState extends State<_PlaceNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(tx(en: 'Name this place', pt: 'Nomear este lugar', es: 'Nombrar este lugar')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: tx(en: 'Place name', pt: 'Nome do lugar', es: 'Nombre del lugar'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
        ),
      ],
    );
  }
}
