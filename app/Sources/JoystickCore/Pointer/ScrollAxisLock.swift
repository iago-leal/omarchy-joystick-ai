import Foundation

/// Prende a rolagem a um eixo por vez, porque o polegar não desce reto e a sobra lateral movia a página para o lado.
///
/// O eixo vale até o analógico voltar ao centro ou até o outro o superar por `switchRatio`, para que a direção não
/// oscile perto da diagonal. No começo do gesto a vertical tem a preferência: a horizontal precisa superá-la pela
/// mesma razão.
public struct ScrollAxisLock: Sendable {
    public static let switchRatio = 1.5

    private enum Axis { case vertical, horizontal }
    private var axis: Axis?

    public init() {}

    /// Recebe o analógico já com zona morta aplicada e devolve só o componente do eixo vigente.
    public mutating func filter(x: Double, y: Double) -> (x: Double, y: Double) {
        guard x != 0 || y != 0 else {
            axis = nil
            return (0, 0)
        }
        switch axis {
        case .horizontal: if abs(y) > abs(x) * Self.switchRatio { axis = .vertical }
        case .vertical, nil: axis = abs(x) > abs(y) * Self.switchRatio ? .horizontal : .vertical
        }
        return axis == .vertical ? (0, y) : (x, 0)
    }
}
