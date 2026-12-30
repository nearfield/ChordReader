# Chord Reader

Logic Pro의 MIDI FX 슬롯에서 현재 코드 이름 하나를 크게 보여주는 Audio Unit(`aumi ChRd SgSt`)이다. 입력된 MIDI는 그대로 통과한다.

    ./build.sh       # build/Chord Reader.component (Command Line Tools만 필요)
    ./tests/run.sh   # 코드 인식, 깜빡임, MIDI 통과와 화면 수명 검사
    ./install.sh     # ~/Library/Audio/Plug-Ins/Components
    auval -strict -v aumi ChRd SgSt

- `src/Chord.h`: 건반 집합에서 코드 이름을 정한다. 근음 후보마다 비용을 매겨 가장 평범한 이름을 고른다.
- `src/Settle.h`: 누르고 떼는 시간 차이를 정리한다. 타이머 없이 마감 시각만 기록한다.
- `src/ChordReader.mm`: MIDI 통과와 상태 저장. MIDI 1.0 바이트와 MIDI 2.0 패킷을 모두 다룬다.
- `src/ChordView.mm`: 화면. 배경은 크기가 바뀔 때, 글자는 코드가 바뀔 때만 그린다.
- `tests/render.mm`: 실제 화면을 PNG로 그린다.
- `tests/play.mm`: 사람처럼 시간차를 두고 코드를 치는 가상 MIDI 건반. Logic에서 직접 확인할 때 쓴다.

창 크기는 금속 테두리의 오른쪽, 아래쪽이나 모서리를 끌어 바꾼다. Logic은 AUv2 창에 크기 조절을 제공하지 않고 화면 크기를 따라온다. 크기는 프로젝트에 저장된다. 설치하거나 교체한 뒤에는 Logic을 다시 시작한다.

서스테인 페달로 울리는 음은 세지 않는다. 이미 저장된 프로젝트를 위해 AU 식별자는 바꾸지 않는다. 이 Mac 전용 로컬 서명이므로 배포하려면 Developer ID 서명과 공증이 필요하다.

## 라이선스

코드는 [MIT](LICENSE)로 공개한다. 다음은 MIT에 포함되지 않는다.

- Sage Street 이름과 로고(`assets/Sage-Street-CI.svg`): 모든 권리를 보유한다. 수정한 버전을 배포할 때는 빼거나 바꾼다.
- `vendor/AudioUnitSDK`: Apple의 코드이며 [Apache License 2.0](vendor/AudioUnitSDK/LICENSE.txt)을 따른다.
