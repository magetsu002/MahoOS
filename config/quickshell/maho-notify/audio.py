"""Notify's bounded adapter to PipeWire-Pulse event-sound restore policy.

Only the standard event role is changed. No sink, application, voice or music
volume is touched. The previous event mute is journaled before mutation.
"""
import ctypes as C
import ctypes.util
import json
import os
from pathlib import Path
import subprocess
import time

EVENT = 'sink-input-by-media-role:event'


class ChannelMap(C.Structure):
    _fields_ = [('channels', C.c_uint8), ('map', C.c_int * 32)]


class Volume(C.Structure):
    _fields_ = [('channels', C.c_uint8), ('values', C.c_uint32 * 32)]


class Entry(C.Structure):
    _fields_ = [('name', C.c_char_p), ('channel_map', ChannelMap), ('volume', Volume), ('device', C.c_char_p), ('mute', C.c_int)]


READ = C.CFUNCTYPE(None, C.c_void_p, C.POINTER(Entry), C.c_int, C.c_void_p)
SUCCESS = C.CFUNCTYPE(None, C.c_void_p, C.c_int, C.c_void_p)


class Pulse:
    def __init__(self):
        self.lib = C.CDLL(ctypes.util.find_library('pulse') or 'libpulse.so.0')
        signatures = {
            'pa_mainloop_new': ([], C.c_void_p),
            'pa_mainloop_get_api': ([C.c_void_p], C.c_void_p),
            'pa_mainloop_iterate': ([C.c_void_p, C.c_int, C.POINTER(C.c_int)], C.c_int),
            'pa_mainloop_free': ([C.c_void_p], None),
            'pa_context_new': ([C.c_void_p, C.c_char_p], C.c_void_p),
            'pa_context_connect': ([C.c_void_p, C.c_char_p, C.c_int, C.c_void_p], C.c_int),
            'pa_context_get_state': ([C.c_void_p], C.c_int),
            'pa_context_disconnect': ([C.c_void_p], None),
            'pa_context_unref': ([C.c_void_p], None),
            'pa_operation_get_state': ([C.c_void_p], C.c_int),
            'pa_operation_unref': ([C.c_void_p], None),
            'pa_ext_stream_restore_read': ([C.c_void_p, READ, C.c_void_p], C.c_void_p),
            'pa_ext_stream_restore_write': ([C.c_void_p, C.c_int, C.POINTER(Entry), C.c_uint, C.c_int, SUCCESS, C.c_void_p], C.c_void_p),
            'pa_ext_stream_restore_delete': ([C.c_void_p, C.POINTER(C.c_char_p), SUCCESS, C.c_void_p], C.c_void_p),
        }
        for name, (args, result) in signatures.items():
            method = getattr(self.lib, name)
            method.argtypes, method.restype = args, result
        self.loop = self.lib.pa_mainloop_new()
        self.context = self.lib.pa_context_new(self.lib.pa_mainloop_get_api(self.loop), b'Maho Notify event audio')
        try:
            if self.lib.pa_context_connect(self.context, None, 1, None) < 0:
                raise RuntimeError('Audio connection failed')
            self.wait(lambda: self.lib.pa_context_get_state(self.context) == 4)
        except BaseException:
            self.close()
            raise

    def wait(self, condition):
        deadline = time.monotonic() + 2
        while not condition():
            if time.monotonic() > deadline or self.lib.pa_context_get_state(self.context) in (5, 6):
                raise RuntimeError('Event audio backend unavailable')
            if self.lib.pa_mainloop_iterate(self.loop, 0, None) < 0:
                raise RuntimeError('Event audio backend disconnected')
            time.sleep(.002)

    def operation(self, operation):
        if not operation:
            raise RuntimeError('Event audio operation unavailable')
        try:
            self.wait(lambda: self.lib.pa_operation_get_state(operation) != 0)
        finally:
            self.lib.pa_operation_unref(operation)

    def read(self):
        found = None
        complete = False
        @READ
        def callback(context, entry, end, userdata):
            nonlocal found, complete
            if end:
                complete = end > 0
            elif entry and entry.contents.name == EVENT.encode():
                # Deep copy pointer fields while the server callback owns them.
                value = entry.contents
                found = {'name': EVENT, 'mute': bool(value.mute),
                         'map': list(value.channel_map.map)[:value.channel_map.channels],
                         'volume': list(value.volume.values)[:value.volume.channels],
                         'device': value.device.decode() if value.device else None}
        self.operation(self.lib.pa_ext_stream_restore_read(self.context, callback, None))
        if not complete:
            raise RuntimeError('Event audio policy could not be read')
        return found

    def write(self, value):
        entry = Entry()
        entry.name = EVENT.encode()
        entry.mute = bool(value['mute'])
        entry.channel_map.channels = len(value['map'])
        entry.volume.channels = len(value['volume'])
        for i, channel in enumerate(value['map']):
            entry.channel_map.map[i] = channel
        for i, volume in enumerate(value['volume']):
            entry.volume.values[i] = volume
        entry.device = value['device'].encode() if value.get('device') else None
        done = []
        @SUCCESS
        def callback(context, success, userdata):
            done.append(bool(success))
        self.operation(self.lib.pa_ext_stream_restore_write(self.context, 2, C.byref(entry), 1, 1, callback, None))
        if done != [True]:
            raise RuntimeError('Event audio policy could not be applied')

    def delete(self):
        done = []
        @SUCCESS
        def callback(context, success, userdata):
            done.append(bool(success))
        names = (C.c_char_p * 2)(EVENT.encode(), None)
        self.operation(self.lib.pa_ext_stream_restore_delete(self.context, names, callback, None))
        if done != [True]:
            raise RuntimeError('Temporary event audio policy could not be removed')

    def close(self):
        if self.context:
            self.lib.pa_context_disconnect(self.context)
            self.lib.pa_context_unref(self.context)
            self.context = None
        if self.loop:
            self.lib.pa_mainloop_free(self.loop)
            self.loop = None


class EventAudio:
    def __init__(self, directory, atomic_json, backend=Pulse):
        self.path = directory / 'event-audio-lease.json'
        self.atomic_json = atomic_json
        self.backend = backend

    def reconcile(self, quiet):
        pulse = self.backend()
        try:
            current = pulse.read()
            lease = json.loads(self.path.read_text()) if self.path.exists() else None
            streams = event_streams()
            if quiet:
                initial = lease is None
                if lease is None:
                    lease = {'version': 1, 'previous': current, 'streams': {}}
                active_keys = {stream_identity(stream) for stream in streams}
                lease['streams'] = {key: value for key, value in lease.get('streams', {}).items() if key in active_keys}
                for stream in streams:
                    key = stream_identity(stream)
                    if key not in lease['streams']:
                        lease['streams'][key] = bool(stream['mute']) if initial else bool(lease['previous'] and lease['previous']['mute'])
                self.atomic_json(self.path, lease, '.audio-lease.')
                value = current or {'name': EVENT, 'mute': False, 'map': [1, 2], 'volume': [65536, 65536], 'device': None}
                if not value['mute']:
                    value['mute'] = True
                    pulse.write(value)
                if not (pulse.read() or {}).get('mute'):
                    raise RuntimeError('Event sound suppression did not verify')
                for stream in streams:
                    if not stream['mute']:
                        set_stream_mute(stream['index'], True)
                if any(not stream['mute'] for stream in event_streams()):
                    raise RuntimeError('Active event stream suppression did not verify')
            elif lease is not None:
                previous = lease['previous']
                if current is not None:
                    # Preserve current event volume/device changes; restore only
                    # the mute bit this adapter owns.
                    current['mute'] = bool(previous and previous['mute'])
                    pulse.write(current)
                if previous is None:
                    pulse.delete()
                actual = pulse.read()
                if bool(actual and actual['mute']) != bool(previous and previous['mute']):
                    raise RuntimeError('Event sound restoration did not verify')
                for stream in streams:
                    expected = lease.get('streams', {}).get(stream_identity(stream), bool(previous and previous['mute']))
                    set_stream_mute(stream['index'], expected)
                expected_streams = {stream_identity(stream): lease.get('streams', {}).get(stream_identity(stream), bool(previous and previous['mute'])) for stream in streams}
                if any(bool(stream['mute']) != expected_streams[stream_identity(stream)] for stream in event_streams() if stream_identity(stream) in expected_streams):
                    raise RuntimeError('Active event stream restoration did not verify')
                self.path.unlink()
            return {'ok': True, 'quiet': bool(quiet), 'scope': 'system-event-role'}
        finally:
            pulse.close()


def event_streams():
    result = subprocess.run(['pactl', '-f', 'json', 'list', 'sink-inputs'], text=True, capture_output=True, timeout=2, check=True)
    rows = json.loads(result.stdout)
    return [row for row in rows if row.get('properties', {}).get('media.role') == 'event']


def stream_identity(stream):
    props = stream.get('properties', {})
    return str(stream['index']) + ':' + str(props.get('object.serial', props.get('application.process.id', ''))) + ':' + str(props.get('node.name', ''))


def set_stream_mute(index, muted):
    result = subprocess.run(['pactl', 'set-sink-input-mute', str(int(index)), '1' if muted else '0'], capture_output=True, timeout=2)
    if result.returncode and any(row['index'] == index for row in event_streams()):
        raise RuntimeError('Event stream mute command failed')
