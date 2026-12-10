"""El acople de ventanas de Windows: Kyora ya no lo apaga, y lo vuelve a encender si una versión anterior lo dejó apagado."""
from kyora.system import snap


def test_repair_turns_on_only_what_windows_settings_want_on():
    state = {snap.SPI_GETWINARRANGING: False, snap.SPI_GETDOCKMOVING: True}
    setters = {snap.SPI_SETWINARRANGING: snap.SPI_GETWINARRANGING, snap.SPI_SETDOCKMOVING: snap.SPI_GETDOCKMOVING}
    calls = []

    def put(setter, on):
        calls.append((setter, on))
        state[setters[setter]] = on
        return True

    assert snap.repair(get=state.get, put=put, wanted=lambda name: True) == 1
    assert calls == [(snap.SPI_SETWINARRANGING, True)] and all(state.values())
    assert snap.repair(get=state.get, put=put, wanted=lambda name: True) == 0          # ya encendido: nada


def test_repair_respects_a_snap_the_user_turned_off_in_windows():
    calls = []
    fixed = snap.repair(get=lambda getter: False, put=lambda s, on: calls.append(s) or True,
                        wanted=lambda name: name != "WindowArrangementActive")
    assert fixed == 1 and calls == [snap.SPI_SETDOCKMOVING]
