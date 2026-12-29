import Foundation

enum CPUMath {
    /// proc_pidinfo가 주는 CPU 시간은 Apple 실리콘에서 마하 틱 단위라서 나노초로 바꿔야 한다.
    /// (Intel은 numer = denom = 1이라 그대로)
    static func nanoseconds(ticks: UInt64, numer: UInt32, denom: UInt32) -> UInt64 {
        guard denom != 0 else { return ticks }
        return UInt64(Double(ticks) * Double(numer) / Double(denom))
    }

    /// 두 번 잰 CPU 시간의 차이를 활성 상태 보기와 같은 퍼센트로 바꾼다 (코어 하나를 다 쓰면 100%).
    static func percent(cpuDelta: UInt64, wallDelta: UInt64) -> Double {
        guard wallDelta > 0 else { return 0 }
        return Double(cpuDelta) / Double(wallDelta) * 100
    }
}
