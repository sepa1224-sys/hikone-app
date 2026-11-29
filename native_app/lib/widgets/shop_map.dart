import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../models/shop.dart';

/// 店舗を点で表示する地図（MapLibre + OpenFreeMap）。
///
/// 見た目は assets/map/hikone_style.json（scripts/build_map_style.py で生成）。
/// 店舗の点は地図の中に直接描くので、数百件でも軽く動く。
class ShopMap extends StatefulWidget {
  const ShopMap({
    super.key,
    required this.shops,
    required this.initialCenter,
    required this.onShopTap,
    required this.onMapTap,
    this.selected,
    this.myLocation,
    this.initialZoom = 14.5,
  });

  final List<Shop> shops;
  final Shop? selected;
  final ll.LatLng? myLocation;
  final ll.LatLng initialCenter;
  final double initialZoom;

  final ValueChanged<String> onShopTap;
  final VoidCallback onMapTap;

  @override
  State<ShopMap> createState() => ShopMapState();
}

const _style = 'assets/map/hikone_style.json';
const _shopLayer = 'shop-dots';

class ShopMapState extends State<ShopMap> {
  ml.MapLibreMapController? _controller;
  bool _styleReady = false;

  /// 指定地点へ地図を動かす。ズームは今より引かない。
  void moveTo(ll.LatLng point, {double minZoom = 16}) {
    final c = _controller;
    if (c == null) return;
    final zoom = max(c.cameraPosition?.zoom ?? minZoom, minZoom);
    c.animateCamera(
      ml.CameraUpdate.newLatLngZoom(_toMl(point), zoom),
      duration: const Duration(milliseconds: 450),
    );
  }

  static ml.LatLng _toMl(ll.LatLng p) => ml.LatLng(p.latitude, p.longitude);

  static Map<String, dynamic> _points(Iterable<(String, ll.LatLng)> items) => {
        'type': 'FeatureCollection',
        'features': [
          for (final (id, p) in items)
            {
              'type': 'Feature',
              'id': id,
              'properties': {'id': id},
              'geometry': {
                'type': 'Point',
                'coordinates': [p.longitude, p.latitude],
              },
            },
        ],
      };

  Map<String, dynamic> get _shopData =>
      _points(widget.shops.map((s) => (s.id, s.position)));

  Map<String, dynamic> get _selectedData => _points([
        if (widget.selected != null)
          (widget.selected!.id, widget.selected!.position),
      ]);

  Map<String, dynamic> get _meData => _points([
        if (widget.myLocation != null) ('me', widget.myLocation!),
      ]);

  void _onMapCreated(ml.MapLibreMapController controller) {
    _controller = controller;
    controller.onFeatureTapped.add(_onFeatureTapped);
  }

  void _onFeatureTapped(
    Point<double> point,
    ml.LatLng coordinates,
    String id,
    String layerId,
    ml.Annotation? annotation,
  ) {
    if (layerId == _shopLayer) widget.onShopTap(id);
  }

  Future<void> _onStyleLoaded() async {
    final c = _controller;
    if (c == null) return;

    await c.addGeoJsonSource('shops', _shopData, promoteId: 'id');
    await c.addCircleLayer(
      'shops',
      _shopLayer,
      const ml.CircleLayerProperties(
        circleColor: '#E60033',
        circleRadius: [
          'interpolate', ['linear'], ['zoom'],
          12, 3.5,
          15, 6,
          18, 9,
        ],
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 2,
      ),
    );

    await c.addGeoJsonSource('selected', _selectedData);
    await c.addCircleLayer(
      'selected',
      'selected-dot',
      const ml.CircleLayerProperties(
        circleColor: '#B00028',
        circleRadius: 12,
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 4,
      ),
      enableInteraction: false,
    );

    await c.addGeoJsonSource('me', _meData);
    await c.addCircleLayer(
      'me',
      'me-dot',
      const ml.CircleLayerProperties(
        circleColor: '#2563EB',
        circleRadius: 8,
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 3,
      ),
      enableInteraction: false,
    );

    if (mounted) setState(() => _styleReady = true);
  }

  @override
  void didUpdateWidget(covariant ShopMap old) {
    super.didUpdateWidget(old);
    final c = _controller;
    if (c == null || !_styleReady) return;

    if (!listEquals(
      old.shops.map((s) => s.id).toList(),
      widget.shops.map((s) => s.id).toList(),
    )) {
      c.setGeoJsonSource('shops', _shopData);
    }
    if (old.selected?.id != widget.selected?.id) {
      c.setGeoJsonSource('selected', _selectedData);
    }
    if (old.myLocation != widget.myLocation) {
      c.setGeoJsonSource('me', _meData);
    }
  }

  @override
  void dispose() {
    _controller?.onFeatureTapped.remove(_onFeatureTapped);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ml.MapLibreMap(
      styleString: _style,
      initialCameraPosition: ml.CameraPosition(
        target: _toMl(widget.initialCenter),
        zoom: widget.initialZoom,
      ),
      minMaxZoomPreference: const ml.MinMaxZoomPreference(10, 19),
      onMapCreated: _onMapCreated,
      onStyleLoadedCallback: _onStyleLoaded,
      onMapClick: (_, __) => widget.onMapTap(),
      trackCameraPosition: true,
      compassEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      // 出典表示（OpenFreeMap / OpenMapTiles / OpenStreetMap）は必須。
      // Web では余白を指定できないため、左下に置いて地図の高さで調整する
      attributionButtonPosition: ml.AttributionButtonPosition.bottomLeft,
    );
  }
}
