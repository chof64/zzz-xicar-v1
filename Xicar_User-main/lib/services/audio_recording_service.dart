import 'dart:async';
import 'dart:io';
import 'package:record/record.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path_provider/path_provider.dart';

class AudioRecordingService {
  static final AudioRecordingService _instance = AudioRecordingService._internal();
  factory AudioRecordingService() => _instance;
  AudioRecordingService._internal();

  final AudioRecorder _recorder = AudioRecorder();
  bool _isRecording = false;
  String? _currentFilePath;
  String? _currentBookingId;
  Timer? _chunkTimer;
  int _chunkIndex = 0;

  bool get isRecording => _isRecording;

  /// Start recording audio for a booking
  /// Records in 5-minute chunks to avoid losing long recordings
  Future<bool> startRecording(String bookingId) async {
    if (_isRecording) return true;

    try {
      if (!await _recorder.hasPermission()) {
        return false;
      }

      _currentBookingId = bookingId;

      // Get existing chunk count so we don't overwrite
      try {
        final docSnap = await FirebaseFirestore.instance
            .collection('AudioRecordings')
            .doc(bookingId)
            .get();
        final chunks = docSnap.data()?['audioChunks'] as List? ?? [];
        _chunkIndex = chunks.length;
      } catch (_) {
        _chunkIndex = 0;
      }

      await _startNewChunk();

      // Upload a chunk every 5 minutes to avoid data loss
      _chunkTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
        await _rotateChunk();
      });

      _isRecording = true;
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Stop recording and upload the final chunk
  Future<void> stopRecording() async {
    if (!_isRecording) return;

    _chunkTimer?.cancel();
    _chunkTimer = null;

    try {
      final path = await _recorder.stop();
      _isRecording = false;

      if (path != null && _currentBookingId != null) {
        await _uploadChunk(path, _chunkIndex);
        // Clean up local file
        final file = File(path);
        if (await file.exists()) await file.delete();
      }

      _currentBookingId = null;
      _currentFilePath = null;
    } catch (e) {
      _isRecording = false;
    }
  }

  Future<void> _startNewChunk() async {
    final dir = await getTemporaryDirectory();
    _currentFilePath = '${dir.path}/xicar_audio_${_currentBookingId}_chunk$_chunkIndex.m4a';

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000, // Low bitrate — good enough for voice, small file
        sampleRate: 22050,
        numChannels: 1,
      ),
      path: _currentFilePath!,
    );
  }

  Future<void> _rotateChunk() async {
    if (!_isRecording || _currentBookingId == null) return;

    try {
      final path = await _recorder.stop();
      if (path != null) {
        // Upload in background, don't block
        _uploadChunk(path, _chunkIndex).then((_) {
          File(path).delete().ignore();
        });
      }
      _chunkIndex++;
      await _startNewChunk();
    } catch (e) {
    }
  }

  /// Upload audio chunk to Firebase Storage and save metadata to Firestore
  Future<void> _uploadChunk(String filePath, int chunkIndex) async {
    final file = File(filePath);
    if (!await file.exists()) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || _currentBookingId == null) return;

    try {
      final storagePath = 'audio_recordings/$_currentBookingId/chunk_$chunkIndex.m4a';
      final ref = FirebaseStorage.instance.ref(storagePath);
      
      await ref.putFile(file, SettableMetadata(contentType: 'audio/m4a'));
      final downloadUrl = await ref.getDownloadURL();

      final chunkData = {
        'index': chunkIndex,
        'url': downloadUrl,
        'uploadedAt': DateTime.now().toIso8601String(),
      };

      final docRef = FirebaseFirestore.instance
          .collection('AudioRecordings')
          .doc(_currentBookingId);

      final docSnap = await docRef.get();

      if (!docSnap.exists) {
        // First chunk — create the document with all metadata + chunk
        final bookingDoc = await FirebaseFirestore.instance
            .collection('bookings')
            .doc(_currentBookingId)
            .get();
        final bookingData = bookingDoc.data() ?? {};

        await docRef.set({
          'bookingId': _currentBookingId,
          'userId': uid,
          'userName': bookingData['userName'] ?? 'Unknown',
          'userPhone': bookingData['userPhone'] ?? '',
          'riderId': bookingData['riderId'] ?? '',
          'riderName': bookingData['riderName'] ?? 'Not assigned',
          'riderPhone': bookingData['riderPhone'] ?? '',
          'riderCarModel': bookingData['riderCarModel'] ?? '',
          'riderPlateNumber': bookingData['riderPlateNumber'] ?? '',
          'pickup': bookingData['pickupLocation'] ?? '',
          'destination': bookingData['destination'] ?? '',
          'fare': bookingData['fare'] ?? 0,
          'recordingStartedAt': FieldValue.serverTimestamp(),
          'lastUpdatedAt': FieldValue.serverTimestamp(),
          'status': 'recording',
          'reviewed': false,
          'audioChunks': [chunkData],
        });
      } else {
        // Document exists — just append the chunk, don't touch other fields
        await docRef.update({
          'lastUpdatedAt': FieldValue.serverTimestamp(),
          'status': 'recording',
          'audioChunks': FieldValue.arrayUnion([chunkData]),
        });
      }

    } catch (e) {
    }
  }

  /// Mark recording as complete in Firestore
  Future<void> markRecordingComplete(String bookingId) async {
    try {
      await FirebaseFirestore.instance
          .collection('AudioRecordings')
          .doc(bookingId)
          .update({
        'status': 'completed',
        'recordingEndedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
    }
  }

  void dispose() {
    _chunkTimer?.cancel();
    _recorder.dispose();
  }
}
