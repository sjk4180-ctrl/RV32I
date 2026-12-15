# RV32I Multi-Cycle CPU with APB Bus

SystemVerilog로 설계한 **RISC-V RV32I 멀티사이클 CPU**와 **AMBA APB 버스 시스템**입니다.
FSM 기반 제어 유닛이 명령어를 단계별로 실행하고, 메모리와 주변장치는 APB 프로토콜로 접근합니다.

> 📅 기간: [YYYY.MM ~ YYYY.MM] · 👤 [개인 / 팀 N명, 담당 역할] · 🛠 SystemVerilog, [Vivado / ModelSim 등]

---

## 📐 시스템 구조

```mermaid
flowchart LR
    ROM[Instruction ROM<br/>128 x 32bit] -->|instr_code| CPU
    subgraph CPU[RV32I CPU]
        CU[Control Unit<br/>FSM] --> DP[Datapath]
    end
    CPU -->|daddr / dwdata / transfer| REQ[APB Requester]
    REQ -->|bus_rdata / ready| CPU
    REQ --> DEC[Address Decoder]
    DEC -->|PSEL0| RAM[APB RAM<br/>128 x 32bit]
    DEC -.->|PSEL1~6| PERI[GPI · GPO · GPIO<br/>FND · UART · ...]
    RAM -->|PRDATA / PREADY| MUX[APB MUX]
    PERI -.-> MUX
    MUX --> REQ
```

| 모듈 | 파일 | 설명 |
|---|---|---|
| `rv32i_top` | `rv32i_cpu.sv` | 최상위 모듈. CPU, ROM, APB Requester, APB RAM 연결 |
| `rv32i_cpu` | `rv32i_cpu.sv` | Control Unit + Datapath |
| `control_unit` | `control_unit.sv` | opcode에 따라 상태를 전이하는 멀티사이클 FSM |
| `datapath` | `datapath.sv` | Register File, ALU, Immediate Extender, PC, 파이프라인 레지스터 |
| `apb_requester` | `apb_requester.sv` | APB Master FSM, Address Decoder, Read MUX |
| `apb_bram` | `apb_ram.sv` | APB Slave 데이터 메모리 |
| `instruction_rom` | `instruction_rom.sv` | `.mem` 파일로 초기화하는 명령어 메모리 |
| `rv32_pkg` | `rv32i_pkg.sv` | opcode, R-type, B-type enum 정의 |

## 🔁 Control Unit FSM

```mermaid
stateDiagram-v2
    [*] --> FETCH
    FETCH --> DECODE
    DECODE --> EXE_R: R-type
    DECODE --> EXE_I: I-type
    DECODE --> EXE_B: B-type
    DECODE --> EXE_LU: LUI
    DECODE --> EXE_AU: AUIPC
    DECODE --> EXE_JL: JAL
    DECODE --> EXE_JR: JALR
    DECODE --> EXE_S: Store
    DECODE --> EXE_IL: Load
    EXE_S --> MEM_S
    EXE_IL --> MEM_IL
    MEM_S --> MEM_S: !ready
    MEM_IL --> MEM_IL: !ready
    EXE_R --> FETCH
    EXE_I --> FETCH
    EXE_B --> FETCH
    EXE_LU --> FETCH
    EXE_AU --> FETCH
    EXE_JL --> FETCH
    EXE_JR --> FETCH
    MEM_S --> FETCH: ready
    MEM_IL --> FETCH: ready (write back)
```

- 대부분의 명령어는 **3사이클**(FETCH → DECODE → EXECUTE)에 끝납니다.
- Load와 Store는 MEM 단계에서 APB `transfer`를 요청하고, `PREADY`가 올 때까지 기다립니다.

## 🚌 APB 버스

**APB Requester FSM**: `IDLE` → `SETUP` (PSEL=1, PENABLE=0) → `ACCESS` (PENABLE=1, PREADY 대기) → `IDLE`

**메모리 맵**

| 주소 | 장치 | PSEL |
|---|---|---|
| `0x1000_0000 ~` | APB RAM (512B) | PSEL0 |
| `0x2000_0000` | GPI | PSEL1 |
| `0x2000_0100` | GPO | PSEL2 |
| `0x2000_0200` | GPIO | PSEL3 |
| `0x2000_0300` | FND | PSEL4 |
| `0x2000_0400` | UART | PSEL5 |
| `0x2000_0500` | (예약) | PSEL6 |

상위 4비트 `PADDR[31:28]`로 RAM과 주변장치 영역을 나누고, 주변장치는 `PADDR[11:8]`로 구분합니다.
현재 주변장치 슬롯(PSEL1~6)은 디코더와 MUX까지 연결되어 있고, 슬레이브는 추후 확장할 예정입니다.

## ✅ 지원 명령어

| 타입 | 명령어 |
|---|---|
| R-type | `ADD` `SUB` `SLL` `SLT` `SLTU` `XOR` `SRL` `SRA` `OR` `AND` |
| I-type | `ADDI` `SLTI` `SLTIU` `XORI` `ORI` `ANDI` `SLLI` `SRLI` `SRAI` |
| Load / Store | `LW` / `SW` |
| B-type | `BEQ` `BNE` `BLT` `BGE` `BLTU` `BGEU` |
| U-type | `LUI` `AUIPC` |
| J-type | `JAL` `JALR` |

## 🧪 테스트 프로그램

`rtl/accum_sum_code.mem`은 아래 C 코드를 RV32I로 컴파일한 기계어입니다.
스택 포인터를 RAM 끝(`0x1000_0200`)으로 설정하고, 함수 호출(`jal` / `ret`)과 스택 접근(`sw` / `lw`)을 함께 검증합니다.

```c
int add(int a, int b) { return a + b; }

int main() {
    int i = 0, sum = 0;
    while (i <= 9) {
        i++;
        sum = add(sum, i);
    }
    while (1);   // 결과: sum = 55 (0x37)
}
```

**시뮬레이션 결과** (Icarus Verilog 12)

```
sum = 55 (0x00000037)
[PASS] 1 ~ 10 누적합 = 55
```

테스트벤치(`tb/tb_rv32i_top.sv`)는 PC가 종료 루프(`0x4C`)에 도달하면 RAM의 `sum` 위치(`0x1000_01E8`)를 읽어 기대값 55와 비교합니다.

**시뮬레이션 파형**

![Simulation waveform](images/waveform.png)

| 신호 | 주소 | 의미 | 변화 |
|---|---|---|---|
| `dmem[122]` | `0x1000_01E8` | `main`의 `sum` | 0 → 1 → 3 → 6 → … → 45 → **55** |
| `dmem[123]` | `0x1000_01EC` | `main`의 `i` | 0 → 1 → … → 10 |
| `dmem[115]` | `0x1000_01CC` | `add()`의 인자 `a` (이전 sum) | 0 → 1 → 3 → … → 45 |
| `dmem[114]` | `0x1000_01C8` | `add()`의 인자 `b` (현재 i) | 1 → 2 → … → 10 |
| `dmem[119]` | `0x1000_01DC` | `add()`가 저장한 반환 주소 `ra` | 60 (`0x3C`, `jal` 다음 명령어) |
| `dmem[118]` | `0x1000_01D8` | `add()`가 저장한 `s0` | 268435968 (`0x1000_0200`) |

- 함수를 호출할 때마다 스택 프레임에 인자, `ra`, `s0`이 저장되는 것을 볼 수 있습니다. 이로써 `JAL`, `JALR(ret)`, `SW`, `LW`, 스택 포인터 연산이 올바르게 동작함을 확인했습니다.
- 마지막에 `instr_code`가 `0000006f`(`j 0`, 종료 루프)에 머물면서 프로그램이 끝납니다.

## 📁 폴더 구조

```
.
├── README.md
├── rtl/
│   ├── rv32i_cpu.sv          # Top + CPU
│   ├── control_unit.sv       # FSM 제어 유닛
│   ├── datapath.sv           # ALU, RegFile, PC, ImmExt, MUX
│   ├── apb_requester.sv      # APB Master, Decoder, MUX
│   ├── apb_ram.sv            # APB RAM
│   ├── instruction_rom.sv    # 명령어 ROM
│   ├── rv32i_pkg.sv          # opcode, 명령어 enum 패키지
│   └── accum_sum_code.mem    # 테스트 프로그램
├── tb/
│   └── tb_rv32i_top.sv       # 누적합 검증 테스트벤치
└── images/
    └── waveform.png          # 시뮬레이션 파형
```

## ▶️ 실행 방법

**Icarus Verilog** (저장소 최상위 폴더에서 실행)

```bash
iverilog -g2012 -o sim.vvp rtl/rv32i_pkg.sv \
  rtl/rv32i_cpu.sv rtl/control_unit.sv rtl/datapath.sv \
  rtl/apb_requester.sv rtl/apb_ram.sv rtl/instruction_rom.sv \
  tb/tb_rv32i_top.sv
vvp sim.vvp
```

**Vivado / ModelSim**

1. `rtl/`과 `tb/`의 `.sv` 파일을 프로젝트에 추가합니다. `rv32i_pkg.sv`를 가장 먼저 컴파일해야 합니다.
2. 시뮬레이션 Top을 `tb_rv32i_top`으로 설정합니다.
3. `instruction_rom.sv`는 `./rtl/accum_sum_code.mem`을 읽으므로, 실행 위치에 맞게 경로를 확인합니다.

## 🔥 트러블슈팅

[설계하면서 겪은 문제와 해결 과정을 적어 주세요. 예: 문제 → 원인 → 해결 → 결과]

## 🚀 개선 계획

- `SB` / `SH` 저장과 `LB` / `LH` / `LBU` / `LHU` 부호 확장 로드 지원
- GPI, GPO, GPIO, FND, UART APB 슬레이브 구현
- FPGA 보드에서 동작 검증
