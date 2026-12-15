package com.cloudwebrtc.webrtc.audio;

import android.annotation.SuppressLint;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioPlaybackCaptureConfiguration;
import android.media.AudioRecord;
import android.media.projection.MediaProjection;
import android.os.Build;
import android.os.Process;
import android.util.Log;

import org.webrtc.audio.JavaAudioDeviceModule;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.ShortBuffer;

public class ScreenAudioMixer implements JavaAudioDeviceModule.AudioBufferCallback {
    public static final ScreenAudioMixer instance = new ScreenAudioMixer();

    private static final String TAG = "ScreenAudioMixer";
    private static final int RATE = 48000;
    private static final int CHANNELS = 2;
    private static final int CHUNK_FRAMES = RATE / 100;
    private static final int PRIME_FRAMES = CHUNK_FRAMES * 4;
    private static final int MAX_FRAMES = CHUNK_FRAMES * 30;

    private final Object lock = new Object();
    private final short[] ring = new short[MAX_FRAMES * CHANNELS * 2];
    private int head = 0;
    private int frames = 0;
    private boolean primed = false;
    private double position = 0;

    private AudioRecord record;
    private Thread thread;
    private volatile boolean running = false;
    private volatile boolean microphoneMuted = false;

    public boolean isActive() {
        return running;
    }

    public void setMicrophoneMuted(boolean muted) {
        microphoneMuted = muted;
    }

    @SuppressLint("MissingPermission")
    public synchronized boolean start(MediaProjection projection) {
        if (running) return true;
        if (projection == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false;
        try {
            AudioPlaybackCaptureConfiguration config = new AudioPlaybackCaptureConfiguration.Builder(projection)
                    .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                    .addMatchingUsage(AudioAttributes.USAGE_GAME)
                    .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                    .excludeUid(Process.myUid())
                    .build();
            AudioFormat format = new AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(RATE)
                    .setChannelMask(AudioFormat.CHANNEL_IN_STEREO)
                    .build();
            int minimum = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_STEREO, AudioFormat.ENCODING_PCM_16BIT);
            record = new AudioRecord.Builder()
                    .setAudioFormat(format)
                    .setBufferSizeInBytes(Math.max(minimum, CHUNK_FRAMES * CHANNELS * 2 * 8))
                    .setAudioPlaybackCaptureConfig(config)
                    .build();
            if (record.getState() != AudioRecord.STATE_INITIALIZED) {
                release();
                return false;
            }
            record.startRecording();
        } catch (Exception e) {
            Log.w(TAG, "screen audio capture unavailable", e);
            release();
            return false;
        }
        synchronized (lock) {
            head = 0;
            frames = 0;
            primed = false;
            position = 0;
        }
        running = true;
        final AudioRecord source = record;
        thread = new Thread(() -> read(source), "screen-audio");
        thread.start();
        return true;
    }

    public synchronized void stop() {
        if (!running && record == null) return;
        running = false;
        if (thread != null) {
            try {
                thread.join(500);
            } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            }
            thread = null;
        }
        release();
        microphoneMuted = false;
        synchronized (lock) {
            frames = 0;
            primed = false;
        }
    }

    private void release() {
        if (record == null) return;
        try {
            if (record.getRecordingState() == AudioRecord.RECORDSTATE_RECORDING) record.stop();
        } catch (IllegalStateException ignored) {
        }
        record.release();
        record = null;
    }

    private void read(AudioRecord source) {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO);
        short[] chunk = new short[CHUNK_FRAMES * CHANNELS];
        while (running) {
            int count = source.read(chunk, 0, chunk.length);
            if (count <= 0) {
                if (count < 0) break;
                continue;
            }
            synchronized (lock) {
                int incoming = count / CHANNELS;
                int capacity = ring.length / CHANNELS;
                for (int i = 0; i < incoming; i++) {
                    int slot = ((head + frames) % capacity) * CHANNELS;
                    ring[slot] = chunk[i * CHANNELS];
                    ring[slot + 1] = chunk[i * CHANNELS + 1];
                    if (frames < capacity) {
                        frames++;
                    } else {
                        head = (head + 1) % capacity;
                    }
                }
                if (frames > MAX_FRAMES) {
                    int drop = frames - PRIME_FRAMES;
                    head = (head + drop) % capacity;
                    frames -= drop;
                }
            }
        }
    }

    private int sample(int frame, int channel) {
        int capacity = ring.length / CHANNELS;
        return ring[((head + frame) % capacity) * CHANNELS + channel];
    }

    @Override
    public long onBuffer(ByteBuffer buffer, int audioFormat, int channelCount, int sampleRate, int bytesRead, long captureTimeNs) {
        if (!running || audioFormat != AudioFormat.ENCODING_PCM_16BIT || channelCount < 1 || sampleRate <= 0) return captureTimeNs;
        ByteBuffer view = buffer.duplicate();
        view.clear();
        ShortBuffer pcm = view.order(ByteOrder.nativeOrder()).asShortBuffer();
        int outFrames = Math.min(bytesRead / 2, pcm.capacity()) / channelCount;
        boolean muted = microphoneMuted;
        double step = (double) RATE / sampleRate;
        synchronized (lock) {
            int needed = (int) Math.ceil(position + outFrames * step) + 1;
            if (!primed && frames >= PRIME_FRAMES) primed = true;
            boolean mix = primed && frames >= needed;
            if (!mix) primed = false;
            for (int i = 0; i < outFrames; i++) {
                int left = 0;
                int right = 0;
                if (mix) {
                    double at = position + i * step;
                    int index = (int) at;
                    double fraction = at - index;
                    left = (int) (sample(index, 0) * (1 - fraction) + sample(index + 1, 0) * fraction);
                    right = (int) (sample(index, 1) * (1 - fraction) + sample(index + 1, 1) * fraction);
                }
                for (int channel = 0; channel < channelCount; channel++) {
                    int offset = i * channelCount + channel;
                    int voice = muted ? 0 : pcm.get(offset);
                    int shared = channelCount == 1 ? (left + right) / 2 : (channel == 0 ? left : right);
                    pcm.put(offset, (short) Math.max(Short.MIN_VALUE, Math.min(Short.MAX_VALUE, voice + shared)));
                }
            }
            if (mix) {
                double end = position + outFrames * step;
                int consumed = (int) end;
                position = end - consumed;
                int capacity = ring.length / CHANNELS;
                head = (head + consumed) % capacity;
                frames -= consumed;
            }
        }
        return captureTimeNs;
    }
}
