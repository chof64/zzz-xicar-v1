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
  Timer? _watchdogTimer;
  int _chunkIndex = 0;

  bool get isRecording => _isRecording;

  /// Start recording audio for a booking
  Future<bool> startRecording(String bookingId) async {
    if (_isRecording) return true;

    try {
      if (!await _recorder.hasPermission()) {
        return false;
      }

      _currentBookingId = bookingId;

      // Get existing chunk count so we don't overwrite previous driver chunks
      try {
        final docSnap = await FirebaseFirestore.instance
            .collection('AudioRecordings')
            .doc(bookingId)
            .get();
        final chunks = docSnap.data()?['driverAudioChunks'] as List? ?? [];
        _chunkIndex = chunks.length;
      } catch (_) {
        _chunkIndex = 0;
      }

      await _startNewChunk();

      // Upload a chunk every 5 minutes
      _chunkTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
        await _rotateChunk();
      });

      // 🔥 WATCHDOG: every 3s check if iOS/Android paused the recorder due to
      // an audio-session interruption (e.g. Google Maps activating voice nav).
      // The `record` iOS plugin auto-pauses on AVAudioSession.began but never
      // auto-resumes — we must resume manually so Audio Protection keeps
      // capturing while the driver is in another app.
      _watchdogTimer?.cancel();
      _watchdogTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
        await _autoResumeIfPaused();
      });

      _isRecording = true;
      return true;
    } catch (e) {
      return false;
    }
  }

  /// If the recorder got paused by an audio-session interruption, resume it.
  /// If it died completely, start a fresh chunk under the next index.
  Future<void> _autoResumeIfPaused() async {
    if (!_isRecording || _currentBookingId == null) return;
    try {
      final paused = await _recorder.isPaused();
      if (paused) {
        await _recorder.resume();
        return;
      }
      final stillRecording = await _recorder.isRecording();
      if (!stillRecording) {
        // Recorder fully died (rare). Rotate to the next chunk index and
        // start over so we don't overwrite the prior chunk.
        _chunkIndex++;
        await _startNewChunk();
      }
    } catch (_) {
      // Best effort — try again on next tick.
    }
  }

  /// Stop recording and upload the final chunk
  Future<void> stopRecording() async {
    if (!_isRecording) return;

    _chunkTimer?.cancel();
    _chunkTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;

    try {
      final path = await _recorder.stop();
      _isRecording = false;

      if (path != null && _currentBookingId != null) {
        await _uploadChunk(path, _chunkIndex);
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
    _currentFilePath = '${dir.path}/xicar_driver_audio_${_currentBookingId}_chunk$_chunkIndex.m4a';

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000,
        sampleRate: 22050,
        numChannels: 1,
        // iOS: keep recording while app is backgrounded AND let other apps
        // (Google Maps voice navigation, music, etc.) keep playing audio.
        // mixWithOthers => don't silence Maps voice nav.
        // defaultToSpeaker + allowBluetooth => mic still works on speaker / BT.
        iosConfig: IosRecordConfig(
          categoryOptions: [
            IosAudioCategoryOption.mixWithOthers,
            IosAudioCategoryOption.defaultToSpeaker,
            IosAudioCategoryOption.allowBluetooth,
            IosAudioCategoryOption.allowBluetoothA2DP,
          ],
        ),
        // Android: standard mic source. Background capture is granted by the
        // app's existing foreground service (foregroundServiceType includes
        // "microphone" — see AndroidManifest.xml).
        androidConfig: AndroidRecordConfig(
          audioSource: AndroidAudioSource.mic,
        ),
      ),
      path: _currentFilePath!,
    );
  }

  /// Verify the recorder is still alive and restart/resume it if the OS killed
  /// or paused it (e.g. after long backgrounding or audio-session interruption).
  /// Safe to call from app-lifecycle resume hooks.
  Future<void> ensureStillRecording() async {
    if (!_isRecording || _currentBookingId == null) return;
    await _autoResumeIfPaused();
  }

  Future<void> _rotateChunk() async {
    if (!_isRecording || _currentBookingId == null) return;

    try {
      final path = await _recorder.stop();
      if (path != null) {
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

    final bookingId = _currentBookingId!;

    try {
      // Store driver recordings in a separate sub-path
      final storagePath = 'audio_recordings/$bookingId/driver_chunk_$chunkIndex.m4a';
      final ref = FirebaseStorage.instance.ref(storagePath);

      await ref.putFile(file, SettableMetadata(contentType: 'audio/mp4'));
      final downloadUrl = await ref.getDownloadURL();

      final chunkData = {
        'index': chunkIndex,
        'url': downloadUrl,
        'uploadedAt': DateTime.now().toIso8601String(),
        'recordedBy': 'driver',
      };

      final docRef = FirebaseFirestore.instance
          .collection('AudioRecordings')
          .doc(bookingId);

      // Use a transaction to prevent race conditions between concurrent chunk uploads
      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final docSnap = await transaction.get(docRef);

        if (!docSnap.exists) {
          // First chunk — create the document with metadata
          final bookingDoc = await FirebaseFirestore.instance
              .collection('bookings')
              .doc(bookingId)
              .get();
          final bookingData = bookingDoc.data() ?? {};

          transaction.set(docRef, {
            'bookingId': bookingId,
            'riderId': uid,
            'riderName': bookingData['riderName'] ?? 'Unknown',
            'riderPhone': bookingData['riderPhone'] ?? '',
            'riderCarModel': bookingData['riderCarModel'] ?? '',
            'riderPlateNumber': bookingData['riderPlateNumber'] ?? '',
            'userId': bookingData['userId'] ?? '',
            'userName': bookingData['userName'] ?? 'Unknown',
            'userPhone': bookingData['userPhone'] ?? '',
            'pickup': bookingData['pickupLocation'] ?? '',
            'destination': bookingData['destination'] ?? '',
            'fare': bookingData['fare'] ?? 0,
            'recordingStartedAt': FieldValue.serverTimestamp(),
            'lastUpdatedAt': FieldValue.serverTimestamp(),
            'status': 'recording',
            'reviewed': false,
            'driverAudioChunks': [chunkData],
          });
        } else {
          // Document exists — append the driver chunk atomically
          transaction.update(docRef, {
            'lastUpdatedAt': FieldValue.serverTimestamp(),
            'driverAudioChunks': FieldValue.arrayUnion([chunkData]),
          });
        }
      });

    } catch (e) {
    }
  }

  /// Mark recording as complete
  Future<void> markRecordingComplete(String bookingId) async {
    try {
      await FirebaseFirestore.instance
          .collection('AudioRecordings')
          .doc(bookingId)
          .update({
        'status': 'completed',
        'driverRecordingStatus': 'completed',
        'driverRecordingEndedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
    }
  }

  void dispose() {
    _chunkTimer?.cancel();
    _watchdogTimer?.cancel();
    _recorder.dispose();
  }
}
