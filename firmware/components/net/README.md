# net/ — layer 2 (frames)

Everything that moves a SAFR frame from one place to another, node side and board side.

Phase 1 components: `siot_link` (`link_iface.h` + backends `link_mesh` [Mesh-Lite + root TCP to
192.168.4.1:5340] and `link_serial` [tablet, 115200 8N1]; Phase 2 adds `link_espnow` beside them —
from `pocs/node/main/node_mesh.c`, `pocs/board/main/tcp_link.c`, `serial_link.c`), `siot_netcore`
(node: emitter, fast-retry, re-announce, downlink dispatch, states — from `node_safr.c`),
`siot_coordinator` (board: root duties, device table, journal, INSTALLATION — from `root_duties.c`,
`board_state.h`, `installation_msg.c`), `siot_provisioning` (setup SoftAP + HTTP contract + envelope
crypto — from `pocs/components/siot_prov`).

Since protocol v3.18 (2026-12-01, written, not run on units) `siot_coordinator` also runs **cause and effect**
(protocol §14.6, §14.10): `src/coord_fx.c` is the engine as pure logic (match, conditions, outputs, `SOUND` and
its repeats, holders and leases of "enquanto durar", `RULE_EVENT`), host-tested in `test_rules_engine.c`;
`src/coord_rules.c` is its place on the board — the tablet's `SET_RULE` / `DEL_RULE` / `GET_RULES` /
`SET_ACTION` / `DEL_ACTION` / `GET_ACTIONS`, and two queues the link rx tasks fill (fire alarms first) and the
coordinator's own task empties, so a rule is never judged in the rx path. `siot_netcore` gained the sounder
hook (`SOUND`, `SILENCE`, `RESET` → `features/siot_siren`) and `OUT_STATE`, byte 24 of the mains heartbeat.
