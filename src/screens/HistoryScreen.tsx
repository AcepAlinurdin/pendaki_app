import React, { useState, useEffect } from 'react';
import { StyleSheet, View, Text, FlatList, TouchableOpacity, Alert } from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { useTheme } from '../utils/ThemeContext';
import { History, Map as MapIcon, ChevronRight, Trash2, Calendar, Clock, Route } from 'lucide-react-native';
import { useNavigation } from '@react-navigation/native';

export default function HistoryScreen() {
  const { theme, isDark } = useTheme();
  const navigation = useNavigation<any>();
  const [trips, setTrips] = useState<any[]>([]);

  useEffect(() => {
    const unsubscribe = loadTrips();
    // We can also use useFocusEffect from react-navigation to reload on tab change
  }, []);

  const loadTrips = async () => {
    try {
      const stored = await AsyncStorage.getItem('saved_trips');
      if (stored) {
        const parsed = JSON.parse(stored);
        setTrips(parsed.sort((a: any, b: any) => b.id - a.id));
      }
    } catch (e) {
      console.error('Failed to load trips');
    }
  };

  const deleteTrip = (id: number) => {
    Alert.alert(
      "Hapus Riwayat",
      "Apakah Anda yakin ingin menghapus data perjalanan ini?",
      [
        { text: "Batal", style: "cancel" },
        { 
          text: "Hapus", 
          style: "destructive",
          onPress: async () => {
            const updated = trips.filter(t => t.id !== id);
            setTrips(updated);
            await AsyncStorage.setItem('saved_trips', JSON.stringify(updated));
          } 
        }
      ]
    );
  };

  const renderItem = ({ item }: { item: any }) => (
    <TouchableOpacity 
      style={[styles.tripCard, { backgroundColor: theme.card, borderColor: theme.border }]}
      onPress={() => navigation.navigate('TripDetail', { trip: item })}
    >
      <View style={styles.cardHeader}>
        <View style={styles.dateContainer}>
          <Calendar color={theme.accent} size={14} />
          <Text style={[styles.dateText, { color: theme.textSecondary }]}>{item.date}</Text>
        </View>
        <TouchableOpacity onPress={() => deleteTrip(item.id)}>
          <Trash2 color={theme.notification} size={18} />
        </TouchableOpacity>
      </View>

      <Text style={[styles.tripTitle, { color: theme.text }]}>Pendakian Gunung</Text>

      <View style={styles.statsRow}>
        <View style={styles.statItem}>
          <Route color={theme.textSecondary} size={16} />
          <Text style={[styles.statValue, { color: theme.text }]}>{item.distance.toFixed(2)} km</Text>
        </View>
        <View style={styles.statItem}>
          <Clock color={theme.textSecondary} size={16} />
          <Text style={[styles.statValue, { color: theme.text }]}>{item.durationStr}</Text>
        </View>
        <View style={styles.statItem}>
          <History color={theme.textSecondary} size={16} />
          <Text style={[styles.statValue, { color: theme.text }]}>{item.paceStr || "--"}</Text>
        </View>
      </View>
    </TouchableOpacity>
  );

  return (
    <View style={[styles.container, { backgroundColor: theme.background }]}>
      {trips.length === 0 ? (
        <View style={styles.emptyContainer}>
          <History color={theme.textSecondary} size={60} strokeWidth={1} />
          <Text style={[styles.emptyText, { color: theme.textSecondary }]}>Belum ada riwayat perjalanan.</Text>
          <Text style={[styles.emptySubText, { color: theme.textSecondary }]}>Mulai merekam pendakian Anda di menu Navigasi.</Text>
        </View>
      ) : (
        <FlatList
          data={trips}
          keyExtractor={item => item.id.toString()}
          renderItem={renderItem}
          contentContainerStyle={styles.listContent}
          onRefresh={loadTrips}
          refreshing={false}
        />
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1 },
  listContent: { padding: 20 },
  tripCard: {
    padding: 15,
    borderRadius: 18,
    borderWidth: 1,
    marginBottom: 15,
    elevation: 3,
  },
  cardHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    marginBottom: 10,
  },
  dateContainer: { flexDirection: 'row', alignItems: 'center' },
  dateText: { fontSize: 12, marginLeft: 6, fontWeight: '500' },
  tripTitle: { fontSize: 18, fontWeight: 'bold', marginBottom: 15 },
  statsRow: { flexDirection: 'row', gap: 20 },
  statItem: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  statValue: { fontSize: 14, fontWeight: '600' },
  emptyContainer: { flex: 1, justifyContent: 'center', alignItems: 'center', padding: 40 },
  emptyText: { fontSize: 18, fontWeight: 'bold', marginTop: 20, textAlign: 'center' },
  emptySubText: { fontSize: 14, marginTop: 10, textAlign: 'center', opacity: 0.7 },
});
