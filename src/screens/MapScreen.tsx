import React, { useState, useEffect, useRef } from 'react';
import { StyleSheet, View, Text, TouchableOpacity, Dimensions, Alert, Modal, TextInput, Image, ImageBackground } from 'react-native';
import MapView, { Polyline, PROVIDER_GOOGLE, Marker } from 'react-native-maps';
import * as Location from 'expo-location';
import { Magnetometer } from 'expo-sensors';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { useTheme } from '../utils/ThemeContext';
import { Upload, ShieldAlert, Play, Square, RotateCcw, X, CheckCircle, Flag, Camera, Image as ImageIcon, Share2, Download } from 'lucide-react-native';
import * as DocumentPicker from 'expo-document-picker';
import * as FileSystem from 'expo-file-system/legacy';
import * as ImagePicker from 'expo-image-picker';
import ViewShot from 'react-native-view-shot';
import * as Sharing from 'expo-sharing';
import { XMLParser } from 'fast-xml-parser';
import Svg, { Polyline as SvgPolyline } from 'react-native-svg';

const RouteSilhouette = ({ points, color, size }: { points: any[], color: string, size: number }) => {
  if (!points || points.length < 2) return null;
  let minLat = points[0].latitude, maxLat = points[0].latitude;
  let minLon = points[0].longitude, maxLon = points[0].longitude;
  points.forEach(p => {
    if (p.latitude < minLat) minLat = p.latitude; if (p.latitude > maxLat) maxLat = p.latitude;
    if (p.longitude < minLon) minLon = p.longitude; if (p.longitude > maxLon) maxLon = p.longitude;
  });
  const rLat = maxLat - minLat || 0.00001, rLon = maxLon - minLon || 0.00001;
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

export default function MapScreen() {
  const { theme, isDark } = useTheme();
  const mapRef = useRef<MapView>(null);
  const viewShotRef = useRef<any>(null);
  
  const [currentLoc, setCurrentLoc] = useState<Location.LocationObject | null>(null);
  const [gpxPath, setGpxPath] = useState<any[]>([]);
  const [isLocked, setIsLocked] = useState(false);
  
  const [heading, setHeading] = useState(0);
  const [flexImage, setFlexImage] = useState<string | null>(null);
  
  const [activeRecording, setActiveRecording] = useState(false);
  const recordingRef = useRef(false);
  const [fullPath, setFullPath] = useState<any[]>([]);
  const [waypoints, setWaypoints] = useState<any[]>([]);
  const [timer, setTimer] = useState(0);
  const [distanceKm, setDistanceKm] = useState(0);
  
  const [showWpModal, setShowWpModal] = useState(false);
  const [wpName, setWpName] = useState('');
  const [showSummaryModal, setShowSummaryModal] = useState(false);

  const [isReplaying, setIsReplaying] = useState(false);
  const [replayPath, setReplayPath] = useState<any[]>([]);
  const [replayHead, setReplayHead] = useState<any | null>(null);

  const haversineDist = (lat1: number, lon1: number, lat2: number, lon2: number) => {
    const R = 6371;
    const dLat = (lat2 - lat1) * Math.PI / 180;
    const dLon = (lon2 - lon1) * Math.PI / 180;
    const a = Math.sin(dLat/2) * Math.sin(dLat/2) +
              Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) * 
              Math.sin(dLon/2) * Math.sin(dLon/2);
    const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1-a));
    return R * c;
  };

  useEffect(() => {
    recordingRef.current = activeRecording;
  }, [activeRecording]);

  useEffect(() => {
    let sub: any;
    Magnetometer.setUpdateInterval(100);
    sub = Magnetometer.addListener(data => {
      let angle = Math.atan2(data.y, data.x) * (180 / Math.PI);
      if (angle < 0) angle += 360;
      setHeading(Math.round(angle));
    });
    return () => sub && sub.remove();
  }, []);

  useEffect(() => {
    let ticker: any;
    if (activeRecording) ticker = setInterval(() => setTimer(t => t + 1), 1000);
    return () => clearInterval(ticker);
  }, [activeRecording]);

  useEffect(() => {
    let watcher: any;
    const initGps = async () => {
      let { status } = await Location.requestForegroundPermissionsAsync();
      if (status !== 'granted') return;
      watcher = await Location.watchPositionAsync(
        { accuracy: Location.Accuracy.BestForNavigation, timeInterval: 1000, distanceInterval: 0 },
        (newLoc) => {
          setCurrentLoc(newLoc); setIsLocked(true);
          if (recordingRef.current) {
            setFullPath(currentPath => {
              const p = { latitude: newLoc.coords.latitude, longitude: newLoc.coords.longitude, altitude: newLoc.coords.altitude };
              if (currentPath.length > 0) {
                const last = currentPath[currentPath.length - 1];
                const d = haversineDist(last.latitude, last.longitude, p.latitude, p.longitude);
                if (d > 0.00001) { setDistanceKm(prevDist => prevDist + d); return [...currentPath, p]; }
                return currentPath;
              }
              return [p];
            });
          }
        }
      );
    };
    initGps();
    return () => { if (watcher) watcher.remove(); };
  }, []);

  const getTimeStr = (s: number) => {
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    const sec = s % 60;
    return h > 0 ? `${h}j ${m}m` : `${m}m ${sec}s`;
  };

  const getAvgPace = () => {
    if (distanceKm < 0.001) return "00'00\"";
    const paceMin = (timer / 60) / distanceKm;
    const m = Math.floor(paceMin);
    const s = Math.round((paceMin - m) * 60);
    return `${m}'${s < 10 ? '0' + s : s}"`;
  };

  const getMaxElev = () => {
    if (fullPath.length === 0) return 0;
    return Math.max(...fullPath.map(p => p.altitude || 0));
  };

  const pickImage = async (useCamera: boolean) => {
    const { status } = useCamera ? await ImagePicker.requestCameraPermissionsAsync() : await ImagePicker.requestMediaLibraryPermissionsAsync();
    if (status !== 'granted') return;
    const result = useCamera ? await ImagePicker.launchCameraAsync({ quality: 0.8 }) : await ImagePicker.launchImageLibraryAsync({ quality: 0.8 });
    if (!result.canceled) setFlexImage(result.assets[0].uri);
  };

  // REPLACED: Use StorageAccessFramework for Android Compatibility
  const saveFlexPhoto = async () => {
    if (!viewShotRef.current) return;
    try {
      const uri = await viewShotRef.current.capture();
      
      const permissions = await FileSystem.StorageAccessFramework.requestDirectoryPermissionsAsync();
      if (permissions.granted) {
        const base64 = await FileSystem.readAsStringAsync(uri, { encoding: FileSystem.EncodingType.Base64 });
        const fileName = `HikingCard_${Date.now()}.jpg`;
        const newUri = await FileSystem.StorageAccessFramework.createFileAsync(
          permissions.directoryUri,
          fileName,
          'image/jpeg'
        );
        await FileSystem.writeAsStringAsync(newUri, base64, { encoding: FileSystem.EncodingType.Base64 });
        Alert.alert("Sukses!", "Hiking Card berhasil disimpan ke folder pilihan Anda.");
        setFlexImage(null);
      }
    } catch (e: any) { 
      Alert.alert("Gagal Simpan", e.message);
    }
  };

  const shareFlexPhoto = async () => {
    if (!viewShotRef.current) return;
    try {
      const uri = await viewShotRef.current.capture();
      if (await Sharing.isAvailableAsync()) {
        await Sharing.shareAsync(uri);
      }
    } catch (e: any) {
      Alert.alert("Gagal Berbagi", e.message);
    }
  };

  const stopRec = () => {
    setActiveRecording(false);
    if (fullPath.length >= 2) setShowSummaryModal(true);
    else { Alert.alert("Info", "Rute terlalu singkat."); setFullPath([]); setTimer(0); setDistanceKm(0); setWaypoints([]); }
  };

  return (
    <View style={styles.container}>
      <MapView
        ref={mapRef} style={styles.map} provider={PROVIDER_GOOGLE} showsUserLocation={true}
        followsUserLocation={!isReplaying && gpxPath.length === 0}
        initialRegion={{ latitude: currentLoc?.coords.latitude || -6.2, longitude: 106.8, latitudeDelta: 0.005, longitudeDelta: 0.005 }}
        mapType="hybrid"
      >
        {gpxPath.length > 0 && <Polyline coordinates={gpxPath} strokeColor="#FF9500" strokeWidth={5} />}
        {(isReplaying ? replayPath : fullPath).length > 0 && (
          <Polyline coordinates={isReplaying ? replayPath : fullPath} strokeColor="#007AFF" strokeWidth={6} />
        )}
        {waypoints.map(wp => (
          <Marker key={wp.id} coordinate={{ latitude: wp.latitude, longitude: wp.longitude }} title={wp.name}>
            <View style={styles.wpMarker}><Flag color="#FFF" size={12} fill="#FFF" /></View>
          </Marker>
        ))}
      </MapView>

      <View style={[styles.headerBox, { backgroundColor: isDark ? 'rgba(30,30,30,0.9)' : 'rgba(255,255,255,0.9)', borderColor: theme.border }]}>
        <View style={styles.infoCol}><Text style={styles.infoLabel}>DISTANCE</Text><Text style={[styles.infoValue, { color: theme.text }]}>{distanceKm.toFixed(2)} km</Text></View>
        <View style={styles.infoCol}><Text style={styles.infoLabel}>PACE</Text><Text style={[styles.infoValue, { color: theme.text }]}>{getAvgPace()}</Text></View>
        <View style={styles.infoCol}><Text style={styles.infoLabel}>TIME</Text><Text style={[styles.infoValue, { color: theme.text }]}>{getTimeStr(timer)}</Text></View>
      </View>

      <View style={styles.footer}>
        <TouchableOpacity style={[styles.btnMain, { backgroundColor: activeRecording ? theme.notification : theme.primary }]} onPress={() => activeRecording ? stopRec() : setActiveRecording(true)}>{activeRecording ? <Square color="#FFF" size={28} fill="#FFF" /> : <Play color="#FFF" size={28} fill="#FFF" />}</TouchableOpacity>
      </View>

      <Modal visible={showSummaryModal} transparent animationType="slide">
        <View style={styles.modalBg}>
          <View style={[styles.modalInner, { backgroundColor: theme.card, borderColor: theme.border }]}>
            <View style={styles.modalTop}><Text style={[styles.modalTitle, { color: theme.text }]}>Ringkasan Trip</Text><TouchableOpacity onPress={() => { setShowSummaryModal(false); setFullPath([]); setTimer(0); setDistanceKm(0); setWaypoints([]); setFlexImage(null); }}><X color={theme.textSecondary} size={24} /></TouchableOpacity></View>
            
            {flexImage ? (
              <View style={styles.flexPreviewContainer}>
                <ViewShot ref={viewShotRef} options={{ format: "jpg", quality: 0.9 }}>
                  <ImageBackground source={{ uri: flexImage }} style={styles.flexImage}>
                    <View style={styles.flexOverlay}>
                      <View style={styles.flexTopRow}><Text style={styles.flexTitle}>HIKING ADVENTURE</Text><Text style={styles.flexDate}>{new Date().toLocaleDateString('id-ID').toUpperCase()}</Text></View>
                      <View style={styles.flexStatsGrid}>
                        <View style={styles.flexStatItem}><Text style={styles.flexStatL}>DISTANCE</Text><Text style={styles.flexStatV}>{distanceKm.toFixed(2)} km</Text></View>
                        <View style={styles.flexStatItem}><Text style={styles.flexStatL}>AVG PACE</Text><Text style={styles.flexStatV}>{getAvgPace()}</Text></View>
                        <View style={styles.flexStatItem}><Text style={styles.flexStatL}>MAX ELEV</Text><Text style={styles.flexStatV}>{getMaxElev().toFixed(0)} m</Text></View>
                        <View style={styles.flexStatItem}>
                           <Text style={styles.flexStatL}>DURATION</Text>
                           <View style={styles.flexRowWithRoute}>
                             <Text style={styles.flexStatV}>{getTimeStr(timer)}</Text>
                             <View style={styles.flexMiniRoute}><RouteSilhouette points={fullPath} color="#FF9500" size={50} /></View>
                           </View>
                        </View>
                      </View>
                    </View>
                  </ImageBackground>
                </ViewShot>
                <View style={styles.flexActionRow}>
                  <TouchableOpacity style={[styles.actionBtn, { backgroundColor: theme.primary }]} onPress={saveFlexPhoto}><Download color="#FFF" size={20} /><Text style={styles.actionBtnText}>Simpan</Text></TouchableOpacity>
                  <TouchableOpacity style={[styles.actionBtn, { backgroundColor: theme.success }]} onPress={shareFlexPhoto}><Share2 color="#FFF" size={20} /><Text style={styles.actionBtnText}>Bagikan</Text></TouchableOpacity>
                </View>
                <TouchableOpacity style={{ alignSelf: 'center', marginTop: 10 }} onPress={() => setFlexImage(null)}><Text style={{ color: theme.textSecondary }}>Ganti Foto</Text></TouchableOpacity>
              </View>
            ) : (
              <View>
                <View style={styles.summaryList}>
                  <View style={styles.sumItem}><Text style={styles.sumLabel}>JARAK</Text><Text style={[styles.sumVal, { color: theme.text }]}>{distanceKm.toFixed(2)} km</Text></View>
                  <View style={styles.sumItem}><Text style={styles.sumLabel}>AVG PACE</Text><Text style={[styles.sumVal, { color: theme.text }]}>{getAvgPace()}</Text></View>
                </View>
                <View style={styles.flexBtnRow}>
                  <TouchableOpacity style={[styles.flexIconBtn, { backgroundColor: theme.primary }]} onPress={() => pickImage(true)}><Camera color="#FFF" size={20} /><Text style={styles.flexBtnText}>Kamera</Text></TouchableOpacity>
                  <TouchableOpacity style={[styles.flexIconBtn, { backgroundColor: theme.accent }]} onPress={() => pickImage(false)}><ImageIcon color="#FFF" size={20} /><Text style={styles.flexBtnText}>Galeri</Text></TouchableOpacity>
                </View>
                <TouchableOpacity style={[styles.btnOutline, { borderColor: theme.accent, marginTop: 20 }]} onPress={async () => {
                  try {
                    const tripData = { id: Date.now(), date: new Date().toLocaleDateString('id-ID'), distance: distanceKm, durationStr: getTimeStr(timer), paceStr: getAvgPace(), path: fullPath, waypoints: waypoints };
                    const stored = await AsyncStorage.getItem('saved_trips');
                    const trips = stored ? JSON.parse(stored) : [];
                    await AsyncStorage.setItem('saved_trips', JSON.stringify([...trips, tripData]));
                    Alert.alert("Sukses", "Riwayat tersimpan.");
                    setShowSummaryModal(false); setFullPath([]); setTimer(0); setDistanceKm(0); setWaypoints([]); setFlexImage(null);
                  } catch (e: any) { Alert.alert("Error", e.message); }
                }}><CheckCircle color={theme.accent} size={20} /><Text style={[styles.btnOutlineText, { color: theme.accent }]}>Simpan Riwayat</Text></TouchableOpacity>
              </View>
            )}
          </View>
        </View>
      </Modal>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1 },
  map: { width: Dimensions.get('window').width, height: Dimensions.get('window').height },
  headerBox: { position: 'absolute', top: 30, left: 20, right: 20, flexDirection: 'row', padding: 15, borderRadius: 15, borderWidth: 1, elevation: 10 },
  infoCol: { flex: 1, alignItems: 'center' },
  infoLabel: { fontSize: 10, fontWeight: 'bold', color: '#888' },
  infoValue: { fontSize: 18, fontWeight: 'bold' },
  footer: { position: 'absolute', bottom: 40, left: 0, right: 0, alignItems: 'center' },
  btnMain: { width: 80, height: 80, borderRadius: 40, justifyContent: 'center', alignItems: 'center', elevation: 10, borderWidth: 4, borderColor: 'rgba(255,255,255,0.2)' },
  wpMarker: { padding: 4, borderRadius: 10, backgroundColor: '#FF9500', borderWidth: 2, borderColor: '#FFF' },
  modalBg: { flex: 1, backgroundColor: 'rgba(0,0,0,0.8)', justifyContent: 'flex-end' },
  modalInner: { padding: 25, borderTopLeftRadius: 35, borderTopRightRadius: 35, borderWidth: 1 },
  modalTop: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginBottom: 20 },
  modalTitle: { fontSize: 20, fontWeight: 'bold' },
  summaryList: { flexDirection: 'row', justifyContent: 'space-between', marginBottom: 20 },
  sumItem: { flex: 1, alignItems: 'center' },
  sumLabel: { fontSize: 10, color: '#888' },
  sumVal: { fontSize: 18, fontWeight: 'bold' },
  flexBtnRow: { flexDirection: 'row', justifyContent: 'center', gap: 15 },
  flexIconBtn: { flexDirection: 'row', alignItems: 'center', padding: 12, borderRadius: 12, gap: 8 },
  flexBtnText: { color: '#FFF', fontWeight: 'bold' },
  flexPreviewContainer: { borderRadius: 20, overflow: 'hidden' },
  flexImage: { width: '100%', aspectRatio: 1, justifyContent: 'flex-end' },
  flexOverlay: { backgroundColor: 'rgba(0,0,0,0.6)', padding: 20, borderTopLeftRadius: 25, borderTopRightRadius: 25 },
  flexTopRow: { flexDirection: 'row', justifyContent: 'space-between', marginBottom: 15 },
  flexTitle: { color: '#FFF', fontSize: 11, fontWeight: 'bold', letterSpacing: 2 },
  flexDate: { color: 'rgba(255,255,255,0.5)', fontSize: 8 },
  flexStatsGrid: { flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'space-between' },
  flexStatItem: { width: '48%', marginBottom: 12 },
  flexStatL: { color: 'rgba(255,255,255,0.4)', fontSize: 8, fontWeight: 'bold' },
  flexStatV: { color: '#FFF', fontSize: 22, fontWeight: 'bold' },
  flexRowWithRoute: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  flexMiniRoute: { marginLeft: 5 },
  flexActionRow: { flexDirection: 'row', marginTop: 15, gap: 10 },
  actionBtn: { flex: 1, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', padding: 15, borderRadius: 15, gap: 8 },
  actionBtnText: { color: '#FFF', fontWeight: 'bold' },
  btnOutline: { flexDirection: 'row', padding: 15, borderRadius: 15, justifyContent: 'center', alignItems: 'center', borderWidth: 1 },
  btnOutlineText: { fontWeight: 'bold', fontSize: 14, marginLeft: 10 },
});
const darkMapStyle = [{ "elementType": "geometry", "stylers": [{ "color": "#242f3e" }] }, { "elementType": "labels.text.fill", "stylers": [{ "color": "#746855" }] }, { "elementType": "labels.text.stroke", "stylers": [{ "color": "#242f3e" }] }, { "featureType": "water", "elementType": "geometry", "stylers": [{ "color": "#17263c" }] }];
