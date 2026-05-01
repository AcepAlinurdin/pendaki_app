import React, { useState, useEffect } from 'react';
import { StyleSheet, View, Text, FlatList, TouchableOpacity, TextInput } from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { useTheme } from '../utils/ThemeContext';
import { CheckCircle2, Circle, Plus, Trash2 } from 'lucide-react-native';
import { ChecklistItem } from '../types';

const INITIAL_ITEMS: ChecklistItem[] = [
  { id: '1', title: 'Tenda Kapasitas 2-3', category: 'Perlengkapan Camp', completed: false },
  { id: '2', title: 'Matras & Sleeping Bag', category: 'Perlengkapan Tidur', completed: false },
  { id: '3', title: 'Kompor & Gas Portable', category: 'Logistik', completed: false },
  { id: '4', title: 'Jaket Gunung (Waterproof)', category: 'Pakaian', completed: false },
  { id: '5', title: 'First Aid Kit (P3K)', category: 'Medis', completed: false },
];

export default function ChecklistScreen() {
  const { theme, isDark } = useTheme();
  const [items, setItems] = useState<ChecklistItem[]>([]);
  const [newItem, setNewItem] = useState('');

  useEffect(() => {
    loadItems();
  }, []);

  const loadItems = async () => {
    try {
      const stored = await AsyncStorage.getItem('checklist_items');
      if (stored) {
        setItems(JSON.parse(stored));
      } else {
        setItems(INITIAL_ITEMS);
      }
    } catch (e) {
      console.error('Failed to load items');
    }
  };

  const saveItems = async (newItems: ChecklistItem[]) => {
    try {
      await AsyncStorage.setItem('checklist_items', JSON.stringify(newItems));
    } catch (e) {
      console.error('Failed to save items');
    }
  };

  const toggleItem = (id: string) => {
    const updated = items.map(item => 
      item.id === id ? { ...item, completed: !item.completed } : item
    );
    setItems(updated);
    saveItems(updated);
  };

  const addItem = () => {
    if (newItem.trim()) {
      const item: ChecklistItem = {
        id: Date.now().toString(),
        title: newItem,
        category: 'Kustom',
        completed: false,
      };
      const updated = [...items, item];
      setItems(updated);
      saveItems(updated);
      setNewItem('');
    }
  };

  const removeItem = (id: string) => {
    const updated = items.filter(item => item.id !== id);
    setItems(updated);
    saveItems(updated);
  };

  const completedCount = items.filter(i => i.completed).length;
  const progress = items.length > 0 ? (completedCount / items.length) * 100 : 0;

  return (
    <View style={[styles.container, { backgroundColor: theme.background }]}>
      <View style={[styles.header, { backgroundColor: theme.card, borderBottomColor: theme.border }]}>
        <View style={styles.progressInfo}>
          <Text style={[styles.progressText, { color: theme.textSecondary }]}>{completedCount} dari {items.length} barang siap</Text>
          <Text style={[styles.progressPercentage, { color: theme.accent }]}>{progress.toFixed(0)}%</Text>
        </View>
        <View style={[styles.progressBarBg, { backgroundColor: theme.border }]}>
          <View style={[styles.progressBarFill, { width: `${progress}%`, backgroundColor: theme.accent }]} />
        </View>
      </View>

      <View style={styles.inputContainer}>
        <TextInput
          style={[styles.input, { backgroundColor: theme.card, color: theme.text, borderColor: theme.border }]}
          placeholder="Tambah barang baru..."
          placeholderTextColor={theme.textSecondary}
          value={newItem}
          onChangeText={setNewItem}
        />
        <TouchableOpacity style={[styles.addButton, { backgroundColor: theme.primary }]} onPress={addItem}>
          <Plus color="#FFFFFF" size={24} />
        </TouchableOpacity>
      </View>

      <FlatList
        data={items}
        keyExtractor={item => item.id}
        renderItem={({ item }) => (
          <View style={[styles.itemRow, { backgroundColor: theme.card, borderColor: theme.border }]}>
            <TouchableOpacity 
              style={styles.itemContent} 
              onPress={() => toggleItem(item.id)}
            >
              {item.completed ? (
                <CheckCircle2 color={theme.success} size={24} />
              ) : (
                <Circle color={theme.textSecondary} size={24} />
              )}
              <View style={styles.itemTextContainer}>
                <Text style={[styles.itemTitle, { color: item.completed ? theme.textSecondary : theme.text }, item.completed && styles.completedText]}>
                  {item.title}
                </Text>
                <Text style={[styles.itemCategory, { color: theme.textSecondary }]}>{item.category}</Text>
              </View>
            </TouchableOpacity>
            <TouchableOpacity onPress={() => removeItem(item.id)}>
              <Trash2 color={theme.notification} size={20} />
            </TouchableOpacity>
          </View>
        )}
        contentContainerStyle={styles.listContent}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  header: {
    padding: 20,
    borderBottomWidth: 1,
  },
  progressInfo: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'flex-end',
    marginBottom: 10,
  },
  progressText: {
    fontSize: 14,
  },
  progressPercentage: {
    fontSize: 24,
    fontWeight: 'bold',
  },
  progressBarBg: {
    height: 8,
    borderRadius: 4,
    overflow: 'hidden',
  },
  progressBarFill: {
    height: '100%',
  },
  inputContainer: {
    flexDirection: 'row',
    padding: 20,
    alignItems: 'center',
  },
  input: {
    flex: 1,
    borderRadius: 12,
    padding: 12,
    borderWidth: 1,
    marginRight: 10,
  },
  addButton: {
    width: 48,
    height: 48,
    borderRadius: 24,
    justifyContent: 'center',
    alignItems: 'center',
  },
  listContent: {
    paddingHorizontal: 20,
    paddingBottom: 20,
  },
  itemRow: {
    flexDirection: 'row',
    alignItems: 'center',
    padding: 15,
    borderRadius: 12,
    marginBottom: 10,
    borderWidth: 1,
  },
  itemContent: {
    flex: 1,
    flexDirection: 'row',
    alignItems: 'center',
  },
  itemTextContainer: {
    marginLeft: 15,
  },
  itemTitle: {
    fontSize: 16,
    fontWeight: '500',
  },
  itemCategory: {
    fontSize: 12,
    marginTop: 2,
  },
  completedText: {
    textDecorationLine: 'line-through',
  },
});
