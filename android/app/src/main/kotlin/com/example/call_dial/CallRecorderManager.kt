package com.example.call_dial

import android.Manifest
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.media.MediaScannerConnection
import android.media.audiofx.LoudnessEnhancer
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import androidx.core.content.ContextCompat
import java.io.File
import java.io.FileInputStream

object CallRecorderManager {
    private const val TAG = "CallRecorderManager"
    private const val PREFS_NAME = "leadpilot_caller_id_prefs"
    private const val KEY_AUTO_RECORD = "auto_record_calls"
    private const val KEY_AUTO_SPEAKER_RECORDING = "auto_speaker_during_recording"
    private const val KEY_STORAGE_LOCATION = "recording_storage_location"
    private const val KEY_AUDIO_SOURCE_PREF = "recording_audio_source"
    private const val KEY_WORKING_AUDIO_SOURCE = "working_audio_source_v2"
    private const val KEY_VOICE_CALL_BLOCKED = "voice_call_blocked_by_os"
    private const val KEY_LAST_SOURCE_NAME = "last_recording_source_name"
    private const val KEY_LAST_HAD_SOUND = "last_recording_has_sound"
    private const val KEY_LAST_WAS_SILENCED = "last_recording_silenced"
    private const val RECORDINGS_DIR = "CallRecordings"

    const val LOCATION_MUSIC = "music"
    const val LOCATION_DOCUMENTS = "documents"
    const val LOCATION_APP_INTERNAL = "internal"

    const val SOURCE_AUTO = "auto"
    const val SOURCE_VOICE_RECOGNITION = "voice_recognition"
    const val SOURCE_MIC = "mic"
    const val SOURCE_VOICE_CALL = "voice_call"
    const val SOURCE_VOICE_COMMUNICATION = "voice_communication"
    const val SOURCE_UNPROCESSED = "unprocessed"
    const val SOURCE_CAMCORDER = "camcorder"

    private val lock = Any()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var recorder: MediaRecorder? = null
    private var currentFile: File? = null
    private var appContext: Context? = null
    private var activePhone: String = ""
    private var activeTimestamp: Long = 0L
    private var activeRecordingDir: File? = null
    private var candidateSources: List<Int> = emptyList()
    private var candidateIndex: Int = 0
    private var currentSource: Int = -1
    private var probeGeneration: Long = 0L
    private var probePeakAmplitude: Int = 0
    private var overallPeakAmplitude: Int = 0
    private var detectedSilencedByOs: Boolean = false

    @Volatile
    var isRecording: Boolean = false
        private set
    @Volatile
    var recordingStartedAtMs: Long = 0L
        private set

    private var player: MediaPlayer? = null
    private var activeFis: FileInputStream? = null
    private var loudnessEnhancer: LoudnessEnhancer? = null
    @Volatile
    var playingPath: String? = null
        private set

    fun isAutoRecordEnabled(context: Context): Boolean {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_AUTO_RECORD, false)
    }

    fun setAutoRecordEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_AUTO_RECORD, enabled)
            .apply()
    }

    fun isAutoSpeakerRecordingEnabled(context: Context): Boolean {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_AUTO_SPEAKER_RECORDING, false)
    }

    fun setAutoSpeakerRecordingEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_AUTO_SPEAKER_RECORDING, enabled)
            .apply()
    }

    fun getRecordingStorageLocation(context: Context): String {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_STORAGE_LOCATION, LOCATION_MUSIC) ?: LOCATION_MUSIC
    }

    fun setRecordingStorageLocation(context: Context, locationKey: String) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_STORAGE_LOCATION, locationKey)
            .apply()
    }

    fun getRecordingAudioSourcePref(context: Context): String {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_AUDIO_SOURCE_PREF, SOURCE_AUTO) ?: SOURCE_AUTO
    }

    fun setRecordingAudioSourcePref(context: Context, sourceKey: String) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_AUDIO_SOURCE_PREF, sourceKey)
            .remove(KEY_WORKING_AUDIO_SOURCE)
            .apply()
    }

    fun getDiagnostics(context: Context): Map<String, Any> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val hasMic = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
        val helperEnabled = CallRecordingAccessibilityService.isEnabled(context)
        val audioSourcePref = getRecordingAudioSourcePref(context)
        val cachedSource = prefs.getInt(KEY_WORKING_AUDIO_SOURCE, -1)
        val lastSourceName = prefs.getString(KEY_LAST_SOURCE_NAME, "") ?: ""
        val lastHadSound = prefs.getBoolean(KEY_LAST_HAD_SOUND, false)
        val lastWasSilenced = prefs.getBoolean(KEY_LAST_WAS_SILENCED, false)
        return mapOf(
            "hasMicPermission" to hasMic,
            "isHelperEnabled" to helperEnabled,
            "audioSource" to audioSourcePref,
            "cachedSourceName" to if (cachedSource >= 0) sourceName(cachedSource) else "",
            "lastSourceName" to lastSourceName,
            "lastHadSound" to lastHadSound,
            "lastWasSilenced" to lastWasSilenced,
            "voiceCallBlocked" to prefs.getBoolean(KEY_VOICE_CALL_BLOCKED, false)
        )
    }

    fun sourceName(source: Int): String {
        return when (source) {
            MediaRecorder.AudioSource.VOICE_CALL -> "Voice Call"
            MediaRecorder.AudioSource.VOICE_RECOGNITION -> "Voice Recognition"
            MediaRecorder.AudioSource.MIC -> "Microphone"
            MediaRecorder.AudioSource.VOICE_COMMUNICATION -> "Voice Communication"
            MediaRecorder.AudioSource.CAMCORDER -> "Camcorder Mic"
            else -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                source == MediaRecorder.AudioSource.UNPROCESSED
            ) {
                "Unprocessed Mic"
            } else {
                "Source $source"
            }
        }
    }

    fun getRecordingsDir(context: Context): File {
        val location = getRecordingStorageLocation(context)
        val dir = try {
            when (location) {
                LOCATION_DOCUMENTS -> {
                    val docDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS)
                    File(docDir, "LeadPilotRecordings")
                }
                LOCATION_APP_INTERNAL -> {
                    val base = context.getExternalFilesDir(null) ?: context.filesDir
                    File(base, RECORDINGS_DIR)
                }
                else -> {
                    val musicDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
                    File(musicDir, "LeadPilotRecordings")
                }
            }
        } catch (_: Exception) {
            val base = context.getExternalFilesDir(null) ?: context.filesDir
            File(base, RECORDINGS_DIR)
        }

        try {
            if (!dir.exists()) {
                val created = dir.mkdirs()
                if (!created && !dir.exists()) {
                    val fallback = File(context.getExternalFilesDir(null) ?: context.filesDir, RECORDINGS_DIR)
                    if (!fallback.exists()) fallback.mkdirs()
                    return fallback
                }
            }
        } catch (_: Exception) {
            val fallback = File(context.getExternalFilesDir(null) ?: context.filesDir, RECORDINGS_DIR)
            if (!fallback.exists()) fallback.mkdirs()
            return fallback
        }
        return dir
    }

    private fun buildSourceCandidates(context: Context): List<Int> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val selected = getRecordingAudioSourcePref(context)
        val ordered = mutableListOf<Int>()

        fun addUnique(src: Int) {
            if (!ordered.contains(src)) ordered.add(src)
        }

        when (selected) {
            SOURCE_VOICE_RECOGNITION -> addUnique(MediaRecorder.AudioSource.VOICE_RECOGNITION)
            SOURCE_MIC -> addUnique(MediaRecorder.AudioSource.MIC)
            SOURCE_VOICE_CALL -> addUnique(MediaRecorder.AudioSource.VOICE_CALL)
            SOURCE_VOICE_COMMUNICATION -> addUnique(MediaRecorder.AudioSource.VOICE_COMMUNICATION)
            SOURCE_CAMCORDER -> addUnique(MediaRecorder.AudioSource.CAMCORDER)
            SOURCE_UNPROCESSED -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    addUnique(MediaRecorder.AudioSource.UNPROCESSED)
                }
            }
            else -> {
                val cached = prefs.getInt(KEY_WORKING_AUDIO_SOURCE, -1)
                if (cached >= 0) {
                    addUnique(cached)
                }
            }
        }

        // Priority for Auto:
        // 1. VOICE_CALL: digital both-sides capture on OEMs that allow it (auto-skips within 1.4s if blocked by OS!)
        // 2. VOICE_RECOGNITION: when Call Audio Helper Accessibility is active (Android 10-15 concurrent policy)
        // 3. UNPROCESSED (API 24+): raw mic audio WITHOUT AEC erasing the remote earpiece sound
        // 4. CAMCORDER: top microphone physically closest to the earpiece speaker
        // 5. MIC / VOICE_COMMUNICATION: final fallbacks
        addUnique(MediaRecorder.AudioSource.VOICE_CALL)
        if (CallRecordingAccessibilityService.isEnabled(context)) {
            addUnique(MediaRecorder.AudioSource.VOICE_RECOGNITION)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            addUnique(MediaRecorder.AudioSource.UNPROCESSED)
        }
        addUnique(MediaRecorder.AudioSource.CAMCORDER)
        addUnique(MediaRecorder.AudioSource.VOICE_RECOGNITION)
        addUnique(MediaRecorder.AudioSource.MIC)
        addUnique(MediaRecorder.AudioSource.VOICE_COMMUNICATION)
        return ordered
    }

    fun startRecording(context: Context, phone: String): Boolean {
        synchronized(lock) {
            if (isRecording) return true
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                Log.w(TAG, "RECORD_AUDIO permission not granted")
                return false
            }

            appContext = context.applicationContext
            activePhone = phone.replace(Regex("[^0-9+]"), "").ifBlank { "unknown" }
            activeTimestamp = System.currentTimeMillis()
            activeRecordingDir = try {
                val dir = File(context.getExternalFilesDir(null) ?: context.filesDir, RECORDINGS_DIR)
                if (!dir.exists()) dir.mkdirs()
                dir
            } catch (_: Exception) {
                val dir = File(context.filesDir, RECORDINGS_DIR)
                if (!dir.exists()) dir.mkdirs()
                dir
            }

            candidateSources = buildSourceCandidates(context)
            candidateIndex = 0
            overallPeakAmplitude = 0
            detectedSilencedByOs = false

            return startNextCandidateLocked(context.applicationContext)
        }
    }

    private fun startNextCandidateLocked(context: Context): Boolean {
        val dir = activeRecordingDir ?: return false
        while (candidateIndex < candidateSources.size) {
            val source = candidateSources[candidateIndex]
            val outFile = File(dir, "call_${activePhone}_${activeTimestamp}.m4a")
            if (tryStartRecorderForSourceLocked(context, source, outFile)) {
                currentSource = source
                probePeakAmplitude = 0
                detectedSilencedByOs = false
                probeGeneration++
                val gen = probeGeneration
                scheduleProbeCheck(gen, step = 1)
                return true
            }
            candidateIndex++
        }

        isRecording = false
        currentFile = null
        recordingStartedAtMs = 0L
        currentSource = -1
        return false
    }

    private fun tryStartRecorderForSourceLocked(context: Context, source: Int, outFile: File): Boolean {
        val configs = listOf(Pair(128000, 44100), Pair(64000, 16000))
        for ((bitRate, sampleRate) in configs) {
            var mr: MediaRecorder? = null
            try {
                if (outFile.exists()) {
                    outFile.delete()
                }
                mr = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    MediaRecorder(context)
                } else {
                    @Suppress("DEPRECATION")
                    MediaRecorder()
                }
                mr.setAudioSource(source)
                mr.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                mr.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                mr.setAudioEncodingBitRate(bitRate)
                mr.setAudioSamplingRate(sampleRate)
                mr.setOutputFile(outFile.absolutePath)
                mr.prepare()
                mr.start()

                recorder = mr
                currentFile = outFile
                isRecording = true
                if (recordingStartedAtMs == 0L) {
                    recordingStartedAtMs = System.currentTimeMillis()
                }
                Log.d(TAG, "Started call recording with source=${sourceName(source)} ($sampleRate Hz) at ${outFile.absolutePath}")
                return true
            } catch (e: Exception) {
                Log.w(TAG, "AudioSource ${sourceName(source)} ($sampleRate Hz) failed: ${e.message}")
                try {
                    mr?.reset()
                    mr?.release()
                } catch (_: Exception) {}
                if (outFile.exists() && outFile.length() == 0L) {
                    outFile.delete()
                }
            }
        }
        return false
    }

    private fun scheduleProbeCheck(generation: Long, step: Int) {
        mainHandler.postDelayed({
            onProbeTick(generation, step)
        }, 350L)
    }

    private fun onProbeTick(generation: Long, step: Int) {
        synchronized(lock) {
            if (!isRecording || generation != probeGeneration) return
            val mr = recorder ?: return
            val ctx = appContext ?: return

            // Measure instantaneous amplitude peak
            val amp = try {
                mr.maxAmplitude
            } catch (_: Exception) {
                0
            }
            if (amp > probePeakAmplitude) probePeakAmplitude = amp
            if (amp > overallPeakAmplitude) overallPeakAmplitude = amp

            // Check Android 10+ AudioRecordingConfiguration to detect OS-enforced silence
            var osSilenced = false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                try {
                    val am = ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    val configs = am?.activeRecordingConfigurations ?: emptyList()
                    for (cfg in configs) {
                        if (cfg.clientAudioSource == currentSource && cfg.isClientSilenced) {
                            osSilenced = true
                            break
                        }
                    }
                } catch (_: Exception) {}
            }
            if (osSilenced) {
                detectedSilencedByOs = true
            }

            // Once real non-silenced audio is verified, cache this AudioSource for future calls
            if (probePeakAmplitude > 0 && !osSilenced) {
                if (currentSource == MediaRecorder.AudioSource.VOICE_CALL) {
                    ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit()
                        .putBoolean(KEY_VOICE_CALL_BLOCKED, false)
                        .apply()
                }
                if (getRecordingAudioSourcePref(ctx) == SOURCE_AUTO) {
                    ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit()
                        .putInt(KEY_WORKING_AUDIO_SOURCE, currentSource)
                        .apply()
                }
                // Keep lightweight monitoring every 1s to track overall audio presence
                if (step < 15) {
                    mainHandler.postDelayed({ onProbeTick(generation, step + 1) }, 1000L)
                }
                return
            }

            // If after ~1.4s (step >= 4 for VOICE_CALL) or ~1.75s (step >= 5) OR OS flagged isClientSilenced, rotate!
            val thresholdStep = if (currentSource == MediaRecorder.AudioSource.VOICE_CALL) 4 else 5
            val shouldRotate = osSilenced || (step >= thresholdStep && probePeakAmplitude == 0)
            if (shouldRotate && candidateIndex + 1 < candidateSources.size) {
                if (currentSource == MediaRecorder.AudioSource.VOICE_CALL) {
                    ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit()
                        .putBoolean(KEY_VOICE_CALL_BLOCKED, true)
                        .apply()
                }
                Log.w(
                    TAG,
                    "Source ${sourceName(currentSource)} yielded silence (amp=$probePeakAmplitude, osSilenced=$osSilenced). Switching to next source..."
                )
                releaseCurrentRecorderLocked(deleteFile = true)
                candidateIndex++
                val rotated = startNextCandidateLocked(ctx)
                if (!rotated) {
                    Log.e(TAG, "All fallback audio sources failed after rotation.")
                }
                return
            }

            if (step < 15) {
                scheduleProbeCheck(generation, step + 1)
            }
        }
    }

    private fun releaseCurrentRecorderLocked(deleteFile: Boolean) {
        val fileToHandle = currentFile
        try {
            recorder?.stop()
        } catch (e: Exception) {
            Log.w(TAG, "stop() error: ${e.message}")
        } finally {
            try {
                recorder?.reset()
                recorder?.release()
            } catch (_: Exception) {}
            recorder = null
            if (deleteFile) {
                try {
                    if (fileToHandle != null && fileToHandle.exists()) {
                        fileToHandle.delete()
                    }
                } catch (_: Exception) {}
            }
        }
    }

    fun stopRecording(context: Context? = null): String? {
        synchronized(lock) {
            if (!isRecording) return null
            probeGeneration++
            val savedFile = currentFile
            val savedPath = savedFile?.absolutePath
            val usedSource = currentSource

            // Sample one final amplitude check before stopping
            try {
                val amp = recorder?.maxAmplitude ?: 0
                if (amp > overallPeakAmplitude) overallPeakAmplitude = amp
            } catch (_: Exception) {}

            releaseCurrentRecorderLocked(deleteFile = false)

            isRecording = false
            recordingStartedAtMs = 0L
            currentFile = null
            currentSource = -1

            val ctx = context ?: appContext
            if (ctx != null) {
                ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putString(KEY_LAST_SOURCE_NAME, if (usedSource >= 0) sourceName(usedSource) else "")
                    .putBoolean(KEY_LAST_HAD_SOUND, overallPeakAmplitude > 0 && !detectedSilencedByOs)
                    .putBoolean(KEY_LAST_WAS_SILENCED, detectedSilencedByOs)
                    .apply()
            }

            if (savedPath != null && File(savedPath).exists() && File(savedPath).length() > 512) {
                if (ctx != null) {
                    exportRecordingToSelectedLocation(ctx, File(savedPath))
                }
                return savedPath
            } else {
                try {
                    if (savedPath != null) File(savedPath).delete()
                } catch (_: Exception) {}
                return null
            }
        }
    }

    fun exportRecordingToSelectedLocation(context: Context, sourceFile: File) {
        val location = getRecordingStorageLocation(context)
        if (location == LOCATION_APP_INTERNAL) {
            return
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val isDocs = location == LOCATION_DOCUMENTS
                val relativePath = if (isDocs) {
                    "${Environment.DIRECTORY_DOCUMENTS}/LeadPilotRecordings"
                } else {
                    "${Environment.DIRECTORY_MUSIC}/LeadPilotRecordings"
                }
                val collection = if (isDocs) {
                    MediaStore.Files.getContentUri("external")
                } else {
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                }
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, sourceFile.name)
                    put(MediaStore.MediaColumns.MIME_TYPE, "audio/mp4")
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val resolver = context.contentResolver
                val uri = resolver.insert(collection, values)
                if (uri != null) {
                    resolver.openOutputStream(uri)?.use { out ->
                        sourceFile.inputStream().use { inp ->
                            inp.copyTo(out)
                        }
                    }
                    values.clear()
                    values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                    Log.d(TAG, "Exported recording to MediaStore ($relativePath): $uri")
                }
            } else {
                val targetDir = getRecordingsDir(context)
                if (!targetDir.exists()) targetDir.mkdirs()
                val targetFile = File(targetDir, sourceFile.name)
                if (targetFile.absolutePath != sourceFile.absolutePath) {
                    sourceFile.copyTo(targetFile, overwrite = true)
                    Log.d(TAG, "Copied recording to target location: ${targetFile.absolutePath}")
                }
                MediaScannerConnection.scanFile(
                    context,
                    arrayOf(targetFile.absolutePath),
                    arrayOf("audio/mp4", "audio/m4a"),
                    null
                )
            }
        } catch (e: Exception) {
            Log.w(TAG, "exportRecordingToSelectedLocation error: ${e.message}")
        }
    }

    fun listRecordings(context: Context): List<Map<String, Any>> {
        val selectedDir = getRecordingsDir(context)
        val appPrivateDir = File(context.getExternalFilesDir(null) ?: context.filesDir, RECORDINGS_DIR)
        val appInternalDir = File(context.filesDir, RECORDINGS_DIR)
        val musicDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)?.let { File(it, "LeadPilotRecordings") }
        val docDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS)?.let { File(it, "LeadPilotRecordings") }

        val dirsToScan = listOfNotNull(appPrivateDir, appInternalDir, selectedDir, musicDir, docDir)
            .distinctBy { it.absolutePath }

        val allFiles = mutableListOf<File>()
        for (dir in dirsToScan) {
            if (dir.exists() && dir.isDirectory) {
                dir.listFiles { file ->
                    file.isFile &&
                    (file.name.endsWith(".m4a") || file.name.endsWith(".mp4") || file.name.endsWith(".3gp")) &&
                    file.length() > 512
                }?.let { allFiles.addAll(it) }
            }
        }

        return allFiles.distinctBy { it.name }.sortedByDescending { it.lastModified() }.map { file ->
            val baseName = file.nameWithoutExtension
            val parts = baseName.split("_")
            val phone = if (parts.size >= 3) parts[1] else ""
            val ts = if (parts.size >= 3) parts[2].toLongOrNull() ?: file.lastModified() else file.lastModified()
            mapOf(
                "path" to file.absolutePath,
                "name" to file.name,
                "phone" to phone,
                "timestampMs" to ts,
                "sizeBytes" to file.length()
            )
        }
    }

    fun deleteRecording(path: String): Boolean {
        if (playingPath == path) {
            stopPlayback()
        }
        return try {
            val file = File(path)
            val name = file.name
            val deleted = file.exists() && file.delete()
            appContext?.let { ctx ->
                val appPrivateDir = File(ctx.getExternalFilesDir(null) ?: ctx.filesDir, RECORDINGS_DIR)
                val musicDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)?.let { File(it, "LeadPilotRecordings") }
                val docDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS)?.let { File(it, "LeadPilotRecordings") }
                listOfNotNull(appPrivateDir, musicDir, docDir).forEach { d ->
                    val duplicate = File(d, name)
                    if (duplicate.exists() && duplicate.absolutePath != file.absolutePath) {
                        duplicate.delete()
                    }
                }
            }
            deleted
        } catch (_: Exception) {
            false
        }
    }

    fun playRecording(path: String, context: Context? = null): Boolean {
        stopPlayback()
        return try {
            val file = File(path)
            if (!file.exists() || file.length() == 0L) {
                Log.w(TAG, "File does not exist or is empty: $path")
                return false
            }

            if (context != null) {
                val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                if (am != null) {
                    if (am.mode != AudioManager.MODE_NORMAL) {
                        am.mode = AudioManager.MODE_NORMAL
                    }
                    am.isSpeakerphoneOn = false
                    val curVol = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                    val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    if (curVol == 0 && maxVol > 0) {
                        am.setStreamVolume(AudioManager.STREAM_MUSIC, (maxVol * 0.7).toInt().coerceAtLeast(1), 0)
                    }
                }
            }

            val fis = FileInputStream(file)
            activeFis = fis
            val mp = MediaPlayer().apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                } else {
                    @Suppress("DEPRECATION")
                    setAudioStreamType(AudioManager.STREAM_MUSIC)
                }
                setDataSource(fis.fd)
                prepare()
                setOnCompletionListener {
                    stopPlayback()
                }
                setOnErrorListener { _, what, extra ->
                    Log.e(TAG, "MediaPlayer error: what=$what, extra=$extra")
                    stopPlayback()
                    true
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                    try {
                        val enhancer = LoudnessEnhancer(audioSessionId)
                        enhancer.setTargetGain(2200) // +22 dB dynamic boost for quiet earpiece/remote audio
                        enhancer.enabled = true
                        loudnessEnhancer = enhancer
                    } catch (_: Exception) {}
                }
                start()
            }
            player = mp
            playingPath = path
            Log.d(TAG, "Successfully started playback: $path (size=${file.length()})")
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to play recording", e)
            stopPlayback()
            false
        }
    }

    fun stopPlayback() {
        try {
            loudnessEnhancer?.enabled = false
            loudnessEnhancer?.release()
        } catch (_: Exception) {}
        loudnessEnhancer = null
        try {
            player?.stop()
        } catch (_: Exception) {}
        try {
            player?.release()
        } catch (_: Exception) {}
        try {
            activeFis?.close()
        } catch (_: Exception) {}
        activeFis = null
        player = null
        playingPath = null
    }

    fun getPlaybackStatus(): Map<String, Any?> {
        val mp = player
        val isPlaying = try { mp?.isPlaying == true } catch (_: Exception) { false }
        val positionMs = try { if (mp != null) mp.currentPosition else 0 } catch (_: Exception) { 0 }
        val durationMs = try { if (mp != null) mp.duration else 0 } catch (_: Exception) { 0 }
        return mapOf(
            "playingPath" to playingPath,
            "isPlaying" to isPlaying,
            "positionMs" to positionMs,
            "durationMs" to durationMs
        )
    }
}
