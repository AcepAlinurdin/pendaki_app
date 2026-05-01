import React, { useRef, useState, useMemo } from 'react';
import { StyleSheet, View, Text, TouchableOpacity, ScrollView, Alert, ImageBackground, Dimensions } from 'react-native';
import MapView, { Polyline, PROVIDER_GOOGLE, Marker } from 'react-native-maps';
import { useTheme } from '../utils/ThemeContext';
import { Share2, Download, ChevronLeft, RotateCcw, Camera, Image as ImageIcon, CheckCircle, X } from 'lucide-react-native';
import * as Sharing from 'expo-sharing';
import * as FileSystem from 'expo-file-system/legacy';
import * as ImagePicker from 'expo-image-picker';
import ViewShot from 'react-native-view-shot';
import * as MediaLibrary from 'expo-media-library';
import Svg, { Polyline as SvgPolyline } from 'react-native-svg';

const RouteSilhouette = ({ points, color, size }: { points: any[], color: string, size: number }) => {
  if (!points || points.length < 2) return null;
  let minLat = points[0].latitude, maxLat = points[0].latitude;
  let minLon = points[0].longitude, maxLon = points[0].longitude;
  points.forEach(p => {
    if (p.latitude < minLat) minLat = p.latitude; if (p.latitude > maxLat) maxLat = p.latitude;
    if (p.longitude < minLon) minLon = p.longitude; if (p.longitude > maxLon) maxLon = p.longitude;
  });
  const rLat = maxLat - minLat || 0.0001, rLon = maxLon - minLon || 0.0001;
  const pad = size * 0.1, dSize = size - pad * 2;
  const svgP = points.map(p => {
    const x = pad + ((p.longitude - minLon) / rLon) * dSize;
    const y = pad + (1 - (p.latitude - minLat) / rLat) * dSize;
    return `${x},${y}`;
  }).join(' ');
  return (
    <Svg width={size} height={size}><SvgPolyline points={svgP} fill="none" stroke={color} strokeWidth="4" strokeLinecap="round" strokeLinejoin="round" /></Svg>
  );
};

export default function TripDetailScreen({ route, navigation }: any) {
  const { trip } = route.params;
  const { theme, isDark } = useTheme();
  const mapRef = useRef<MapView>(null);
  const viewShotRef = useRef<any>(null);

  const [isReplaying, setIsReplaying] = useState(false);
  const [replayPath, setReplayPath] = useState<any[]>([]);
  const [replayHead, setReplayHead] = useState<any | null>(null);
  const [flexImage, setFlexImage] = useState<string | null>(null);

  const maxElev = useMemo(() => {
    if (!trip.path) return 0;
    return Math.max(...trip.path.map((p: any) => p.altitude || 0));
  }, [trip.path]);

  const startReplay = async () => {
    if (isReplaying) return;
    setIsReplaying(true); setReplayPath([]);
    mapRef.current?.animateCamera({ center: trip.path[0], altitude: 1500, pitch: 45 }, { duration: 2000 });
    await new Promise(r => setTimeout(r, 2200));
    for (let i = 0; i < trip.path.length; i++) {
      setReplayPath(prev => [...prev, trip.path[i]]);
      setReplayHead(trip.path[i]);
      mapRef.current?.animateCamera({ center: trip.path[i] }, { duration: 400 });
      await new Promise(r => setTimeout(r, 400));
    }
    setIsReplaying(false); setReplayHead(null);
  };

  const pickImage = async (useCamera: boolean) => {
    const { status } = useCamera ? await ImagePicker.requestCameraPermissionsAsync() : await ImagePicker.requestMediaLibraryPermissionsAsync();
    if (status !== 'granted') return;
    const result = useCamera ? await ImagePicker.launchCameraAsync({ quality: 0.8 }) : await ImagePicker.launchImageLibraryAsync({ quality: 0.8 });
    if (!result.canceled) setFlexImage(result.assets[0].uri);
  };

  const saveFlexPhoto = async () => {
    try {
      const { status } = await MediaLibrary.requestPermissionsAsync();
      if (status !== 'granted') return;
      const uri = await viewShotRef.current.capture();
      await MediaLibrary.saveToLibraryAsync(uri);
      Alert.alert("Sukses", "Hiking Card tersimpan!");
      setFlexImage(null);
    } catch (e) { Alert.alert("Error", "Gagal."); }
  };

  const downloadGPX = async () => {
    let gpx = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="PendakiApp">`;
    if (trip.waypoints) trip.waypoints.forEach((wp:any) => { gpx += `<wpt lat="${wp.latitude}" lon="${wp.longitude}"><name>${wp.name}</name></wpt>`; });
    gpx += `<trk><name>Trip ${trip.date}</name><trkseg>`;
    trip.path.forEach((p:any) => { gpx += `<trkpt lat="${p.latitude}" lon="${p.longitude}"></trkpt>`; });
    gpx += `</trkseg></trk></gpx>`;
    try {
      const perms = await FileSystem.StorageAccessFramework.requestDirectoryPermissionsAsync();
      if (perms.granted) {
        const uri = await FileSystem.StorageAccessFramework.createFileAsync(perms.directoryUri, `Trip_${trip.id}.gpx`, 'text/xml');
        await FileSystem.writeAsStringAsync(uri, gpx);
        Alert.alert("Sukses", "GPX Tersimpan.");
      }
    } catch(e) { Alert.alert("Gagal", "Error."); }
  };

  return (
    <View style={[styles.container, { backgroundColor: theme.background }]}>
      <View style={styles.header}>
        <TouchableOpacity onPress={() => navigation.goBack()}><ChevronLeft color={theme.text} size={28} /></TouchableOpacity>
        <Text style={[styles.headerTitle, { color: theme.text }]}>Detail Trip</Text>
        <View style={styles.headerRight}>
          <TouchableOpacity onPress={downloadGPX} style={styles.iconBtn}><Download color={theme.text} size={22} /></TouchableOpacity>
          <TouchableOpacity onPress={() => {}} style={styles.iconBtn}><Share2 color={theme.text} size={22} /></TouchableOpacity>
        </View>
      </View>

      <ScrollView showsVerticalScrollIndicator={false}>
        <View style={styles.mapContainer}>
          <MapView ref={mapRef} style={styles.map} provider={PROVIDER_GOOGLE} mapType="hybrid" initialRegion={{ latitude: trip.path[0].latitude, longitude: trip.path[0].longitude, latitudeDelta: 0.01, longitudeDelta: 0.01 }}>
            <Polyline coordinates={isReplaying ? replayPath : trip.path} strokeColor="#007AFF" strokeWidth={5} />
            {isReplaying && replayHead && <Marker coordinate={replayHead} anchor={{ x: 0.5, y: 0.5 }} flat={true}><View style={styles.snakeHead} /></Marker>}
          </MapView>
          <TouchableOpacity style={styles.replayBtn} onPress={startReplay}><RotateCcw color="#FFF" size={20} /><Text style={styles.replayText}>Replay</Text></TouchableOpacity>
        </View>

        <View style={styles.statsContainer}>
          <Text style={[styles.dateText, { color: theme.textSecondary }]}>{trip.date}</Text>
          <View style={styles.statsRow}>
            <View style={styles.statBox}><Text style={styles.statLabel}>JARAK</Text><Text style={[styles.statValue, { color: theme.text }]}>{trip.distance.toFixed(2)} km</Text></View>
            <View style={styles.statBox}><Text style={styles.statLabel}>WAKTU</Text><Text style={[styles.statValue, { color: theme.text }]}>{trip.durationStr}</Text></View>
            <View style={styles.statBox}><Text style={styles.statLabel}>PACE</Text><Text style={[styles.statValue, { color: theme.text }]}>{trip.paceStr}</Text></View>
          </View>
        </View>

        <View style={[styles.flexSection, { borderTopColor: theme.border }]}>
          <Text style={[styles.sectionTitle, { color: theme.text }]}>Hiking Card Flex 📸</Text>
          <Text style={styles.sectionDesc}>Pamerkan rute siluet dan statistik rekap pendakianmu.</Text>
          
          {flexImage ? (
            <View style={styles.previewBox}>
              <ViewShot ref={viewShotRef} options={{ format: "jpg", quality: 0.9 }}>
                <ImageBackground source={{ uri: flexImage }} style={styles.flexImage}>
                  <View style={styles.flexOverlay}>
                    <View style={styles.flexTopRow}><Text style={styles.flexTitle}>HIKING ADVENTURE</Text><Text style={styles.flexDate}>{trip.date.toUpperCase()}</Text></View>
                    <View style={styles.flexStatsGrid}>
                      <View style={styles.flexStatItem}><Text style={styles.flexStatL}>DISTANCE</Text><Text style={styles.flexStatV}>{trip.distance.toFixed(2)} km</Text></View>
                      <View style={styles.flexStatItem}><Text style={styles.flexStatL}>AVG PACE</Text><Text style={styles.flexStatV}>{trip.paceStr}</Text></View>
                      <View style={styles.flexStatItem}><Text style={styles.flexStatL}>MAX ELEV</Text><Text style={styles.flexStatV}>{maxElev.toFixed(0)} m</Text></View>
                      <View style={styles.flexStatItem}>
                         <Text style={styles.flexStatL}>DURATION</Text>
                         <View style={styles.flexRowWithRoute}>
                            <Text style={styles.flexStatV}>{trip.durationStr}</Text>
                            <View style={styles.flexMiniRoute}>
                               <RouteSilhouette points={trip.path} color="#FF9500" size={60} />
                            </View>
                         </View>
                      </View>
                    </View>
                  </View>
                </ImageBackground>
              </ViewShot>
              <View style={styles.flexActionRow}>
                <TouchableOpacity style={[styles.actionBtn, { backgroundColor: theme.success }]} onPress={saveFlexPhoto}><CheckCircle color="#FFF" size={20} /><Text style={styles.actionBtnText}>Simpan & Pamerkan</Text></TouchableOpacity>
                <TouchableOpacity style={styles.cancelBtn} onPress={() => setFlexImage(null)}><X color={theme.textSecondary} size={20} /></TouchableOpacity>
              </View>
            </View>
          ) : (
            <View style={styles.flexBtnRow}>
              <TouchableOpacity style={[styles.flexBtn, { backgroundColor: theme.primary }]} onPress={() => pickImage(true)}><Camera color="#FFF" size={22} /><Text style={styles.flexBtnText}>Kamera</Text></TouchableOpacity>
              <TouchableOpacity style={[styles.flexBtn, { backgroundColor: theme.accent }]} onPress={() => pickImage(false)}><ImageIcon color="#FFF" size={22} /><Text style={styles.flexBtnText}>Galeri</Text></TouchableOpacity>
            </View>
          )}
        </View>
      </ScrollView>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1 },
  header: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingHorizontal: 20, paddingTop: 50, paddingBottom: 20 },
  headerTitle: { fontSize: 18, fontWeight: 'bold' },
  headerRight: { flexDirection: 'row' },
  iconBtn: { marginLeft: 15, padding: 5 },
  mapContainer: { height: 350, marginHorizontal: 20, borderRadius: 25, overflow: 'hidden', elevation: 10 },
  map: { flex: 1 },
  replayBtn: { position: 'absolute', bottom: 20, right: 20, backgroundColor: '#007AFF', flexDirection: 'row', alignItems: 'center', paddingVertical: 10, paddingHorizontal: 15, borderRadius: 20, elevation: 5 },
  replayText: { color: '#FFF', fontWeight: 'bold', marginLeft: 8 },
  statsContainer: { padding: 25 },
  dateText: { fontSize: 14, fontWeight: 'bold', marginBottom: 15 },
  statsRow: { flexDirection: 'row', justifyContent: 'space-between' },
  statBox: { alignItems: 'flex-start' },
  statLabel: { fontSize: 10, fontWeight: 'bold', color: '#888', marginBottom: 5 },
  statValue: { fontSize: 20, fontWeight: 'bold' },
  snakeHead: { width: 16, height: 16, borderRadius: 8, backgroundColor: '#007AFF', borderWidth: 2, borderColor: '#FFF' },
  flexSection: { padding: 25, borderTopWidth: 1, marginTop: 10 },
  sectionTitle: { fontSize: 20, fontWeight: 'bold', marginBottom: 5 },
  sectionDesc: { fontSize: 12, color: '#888', marginBottom: 20 },
  flexBtnRow: { flexDirection: 'row', gap: 15 },
  flexBtn: { flex: 1, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', padding: 15, borderRadius: 15, gap: 10 },
  flexBtnText: { color: '#FFF', fontWeight: 'bold' },
  previewBox: { borderRadius: 30, overflow: 'hidden', elevation: 15 },
  flexImage: { width: '100%', aspectRatio: 1, justifyContent: 'flex-end' },
  flexOverlay: { backgroundColor: 'rgba(0,0,0,0.6)', padding: 25, borderTopLeftRadius: 35, borderTopRightRadius: 35 },
  flexTopRow: { flexDirection: 'row', justifyContent: 'space-between', marginBottom: 20 },
  flexTitle: { color: '#FFF', fontSize: 12, fontWeight: 'bold', letterSpacing: 3 },
  flexDate: { color: 'rgba(255,255,255,0.5)', fontSize: 9 },
  flexStatsGrid: { flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'space-between' },
  flexStatItem: { width: '48%', marginBottom: 15 },
  flexStatL: { color: 'rgba(255,255,255,0.4)', fontSize: 9, fontWeight: 'bold' },
  flexStatV: { color: '#FFF', fontSize: 24, fontWeight: 'bold' },
  flexRowWithRoute: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  flexMiniRoute: { marginLeft: 10 },
  flexActionRow: { flexDirection: 'row', marginTop: 15, gap: 10 },
  actionBtn: { flex: 1, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', padding: 18, borderRadius: 20, gap: 10 },
  actionBtnText: { color: '#FFF', fontWeight: 'bold', fontSize: 16 },
  cancelBtn: { padding: 18, borderRadius: 20, backgroundColor: 'rgba(128,128,128,0.1)', justifyContent: 'center' },
});
