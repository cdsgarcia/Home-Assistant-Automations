"""ES-UP address pinning in custom_components/jbd_config/pack.py (HA/bleak stubbed).

Every pack's BLE reaches the shared RS485 bus, so a fallback address reads/writes another pack.
"""
import asyncio
import importlib.util
import pathlib
import sys
import types

import pytest

ROOT = pathlib.Path(__file__).parents[1] / "custom_components/jbd_config"


class HomeAssistantError(Exception):
    pass


def _stub(name, **attrs):
    mod = types.ModuleType(name)
    mod.__dict__.update(attrs)
    sys.modules.setdefault(name, mod)


for name, attrs in {
    "bleak": {}, "bleak.exc": {"BleakError": type("BleakError", (Exception,), {})},
    "bleak_retry_connector": {"BleakClientWithServiceCache": object, "establish_connection": None},
    "homeassistant": {}, "homeassistant.components": {"bluetooth": None},
    "homeassistant.config_entries": {"ConfigEntryState": None},
    "homeassistant.core": {"HomeAssistant": object, "callback": lambda f: f},
    "homeassistant.exceptions": {"HomeAssistantError": HomeAssistantError},
}.items():
    _stub(name, **attrs)

pkg = types.ModuleType("jbdc")
pkg.__path__ = [str(ROOT)]
sys.modules["jbdc"] = pkg
for mod in ("protocol", "pack"):
    spec = importlib.util.spec_from_file_location(f"jbdc.{mod}", ROOT / f"{mod}.py")
    m = importlib.util.module_from_spec(spec)
    sys.modules[f"jbdc.{mod}"] = m
    spec.loader.exec_module(m)
JbdPack = sys.modules["jbdc.pack"].JbdPack
Err = sys.modules["jbdc.pack"].HomeAssistantError


def test_pinned_pack_never_falls_back():
    p = JbdPack(None, "M1", "AA:C2:37:01:B9:02", "123456", esup_address=1)
    assert p._esup_addrs(None) == (1,)
    assert p._esup_addrs(None, write=True) == (1,)
    assert p._esup_addrs((1,), write=True) == (1,)
    assert p._esup_addrs((2,)) == (2,)  # explicit diagnostic read is allowed
    with pytest.raises(Err):
        p._esup_addrs((2,), write=True)
    with pytest.raises(Err):
        p._esup_addrs((1, 2), write=True)


def test_unpinned_pack_writes_need_one_explicit_address():
    p = JbdPack(None, "M1", "AA:C2:37:01:B9:02", "123456")
    assert p._esup_addrs(None)[0] == 1
    with pytest.raises(Err):
        p._esup_addrs(None, write=True)
    with pytest.raises(Err):
        p._esup_addrs((1, 2), write=True)
    assert p._esup_addrs((3,), write=True) == (3,)


def test_failed_dvdp_exit_is_retried_in_a_new_session(monkeypatch):
    pack_mod = sys.modules["jbdc.pack"]

    class Client:
        async def start_notify(self, *a): pass
        async def disconnect(self): pass

    class Session:
        def __init__(self, *a): self.on_notify = None
        async def authenticate(self, pw): return "ok"
        async def esup_read(self, *a): return bytes(40)
        async def esup_write(self, addr, reg, value):
            if (reg, value) == (pack_mod.ESUP_MODE_REG, pack_mod.ESUP_MODE_NORMAL):
                raise TimeoutError
            return "ack"

    async def connect():
        return Client()

    retried = []

    async def gain_exit(addr):
        retried.append(addr)

    async def no_sleep(_):
        pass

    monkeypatch.setattr(pack_mod, "JbdSession", Session)
    monkeypatch.setattr(pack_mod.asyncio, "sleep", no_sleep)
    p = JbdPack(None, "M1", "AA:C2:37:01:B9:02", "123456", esup_address=1)
    monkeypatch.setattr(p, "_connect", connect)
    monkeypatch.setattr(p, "_gain_exit", gain_exit)
    asyncio.run(p._gain_session((1,), {0: 10000}))
    assert retried == [1]


def test_only_the_pinned_address_counts_as_own():
    pinned = JbdPack(None, "M1", "AA:C2:37:01:B9:02", "123456", esup_address=1)
    assert pinned._is_own_addr(1) and not pinned._is_own_addr(2) and not pinned._is_own_addr(None)
    unpinned = JbdPack(None, "M1", "AA:C2:37:01:B9:02", "123456")
    assert not unpinned._is_own_addr(1)
