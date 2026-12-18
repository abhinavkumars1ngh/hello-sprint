import Flutter
import ModelIO
import SceneKit
import SceneKit.ModelIO
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "Sanrio3DRunner") {
      registrar.register(
        Sanrio3DRunnerFactory(messenger: registrar.messenger()),
        withId: "sanrio_3d_runner"
      )
    }
  }
}

final class Sanrio3DRunnerFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return Sanrio3DRunnerPlatformView(frame: frame, viewId: viewId, messenger: messenger)
  }
}

private struct BackgroundProp {
  let node: SCNNode
  let side: Float // -1 left, +1 right
  let slotIndex: Int
  let baseYaw: Float
}

final class Sanrio3DRunnerPlatformView: NSObject, FlutterPlatformView {
  private let scnView: SCNView
  private let scene: SCNScene
  private let characterAnchor: SCNNode
  private let chaserAnchor: SCNNode
  private let bgRoot: SCNNode
  private let channel: FlutterMethodChannel

  private var modelCache: [String: SCNNode] = [:]
  private var activeCharacterId: String = ""
  private var activeModelNode: SCNNode?
  private var bgProps: [BackgroundProp] = []

  init(frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger) {
    self.scnView = SCNView(frame: frame)
    self.scene = SCNScene()
    self.characterAnchor = SCNNode()
    self.chaserAnchor = SCNNode()
    self.bgRoot = SCNNode()
    self.channel = FlutterMethodChannel(
      name: "sanrio_3d_runner/control",
      binaryMessenger: messenger
    )
    super.init()

    setupScene()
    setupView()
    loadCharacter("cinnamoroll")
    setupChaser()
    setupBackgroundFriends()

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "updateState", let args = call.arguments as? [String: Any] {
        self.applyState(args)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func view() -> UIView {
    return scnView
  }

  private func setupView() {
    scnView.scene = scene
    scnView.backgroundColor = .clear
    scnView.isOpaque = false
    scnView.isUserInteractionEnabled = false
    scnView.antialiasingMode = .multisampling4X
    scnView.preferredFramesPerSecond = 60
    scnView.rendersContinuously = true
    scnView.autoenablesDefaultLighting = false
  }

  private func setupScene() {
    scene.background.contents = UIColor.clear

    // Camera calibrated to match Flutter's 3-lane perspective track:
    // y = 0 lands at ~84% screen height (right on the ground shadow), and
    // x = ±0.86 lands dead-center in the left/right track lanes!
    let cameraNode = SCNNode()
    let camera = SCNCamera()
    camera.fieldOfView = 42.0
    camera.zNear = 0.1
    camera.zFar = 65.0
    cameraNode.camera = camera
    cameraNode.position = SCNVector3(0, 3.2, 8.5)
    cameraNode.look(at: SCNVector3(0, 2.15, 0))
    scene.rootNode.addChildNode(cameraNode)

    // Bright pastel studio-anime lighting (key + sky fill + rim + warm ambient)
    let ambient = SCNNode()
    ambient.light = SCNLight()
    ambient.light?.type = .ambient
    ambient.light?.color = UIColor(red: 1.0, green: 0.98, blue: 0.99, alpha: 1.0)
    ambient.light?.intensity = 700
    scene.rootNode.addChildNode(ambient)

    let keyLight = SCNNode()
    keyLight.light = SCNLight()
    keyLight.light?.type = .directional
    keyLight.light?.color = UIColor(red: 1.0, green: 0.98, blue: 0.94, alpha: 1.0)
    keyLight.light?.intensity = 960
    keyLight.eulerAngles = SCNVector3(-Float.pi / 3.2, Float.pi / 5.0, 0)
    scene.rootNode.addChildNode(keyLight)

    let rimLight = SCNNode()
    rimLight.light = SCNLight()
    rimLight.light?.type = .directional
    rimLight.light?.color = UIColor(red: 0.84, green: 0.94, blue: 1.0, alpha: 1.0)
    rimLight.light?.intensity = 540
    rimLight.eulerAngles = SCNVector3(-Float.pi / 6.0, Float.pi, 0)
    scene.rootNode.addChildNode(rimLight)

    scene.rootNode.addChildNode(bgRoot)
    scene.rootNode.addChildNode(characterAnchor)
    chaserAnchor.isHidden = true
    scene.rootNode.addChildNode(chaserAnchor)
  }

  /// Loads Chowder Nano as the mischievous 3D villain chasing behind the player!
  private func setupChaser() {
    if let chowder = loadNormalizedModel(assetName: "chaser_chowder", targetMaxDim: 1.05, baseYaw: 0.0) {
      chaserAnchor.addChildNode(chowder)
    }
  }

  /// Loads Tuxedo Sam, Pompompurin 2, Pochacco, and the new Cinnamoroll onto floating 3D
  /// pastel cloud-balcony pedestals flanking both sides of the sky-café boardwalk!
  private func setupBackgroundFriends() {
    let specs: [(file: String, targetDim: Float, side: Float)] = [
      ("bg_tuxedo_sam", 1.35, -1.0),
      ("bg_pompompurin_2", 1.45, 1.0),
      ("pochacco", 1.35, -1.0),
      ("cinnamoroll", 1.25, 1.0),
      ("bg_tuxedo_sam", 1.35, -1.0),
      ("cinnamoroll", 1.25, 1.0),
    ]

    var loadedTemplates: [String: SCNNode] = [:]
    for (idx, spec) in specs.enumerated() {
      let template: SCNNode
      if let existing = loadedTemplates[spec.file] {
        template = existing.clone()
      } else if let fresh = loadNormalizedModel(assetName: spec.file, targetMaxDim: spec.targetDim, baseYaw: 0.0) {
        loadedTemplates[spec.file] = fresh
        template = fresh.clone()
      } else {
        continue
      }

      let wrapper = SCNNode()
      // Cute 3D floating pastel cloud terrace beneath each cheering friend
      let pedestal = makeCloudPedestal(tint: idx % 2 == 0
        ? UIColor(red: 1.0, green: 0.86, blue: 0.93, alpha: 1.0)
        : UIColor(red: 0.80, green: 0.94, blue: 1.0, alpha: 1.0))
      wrapper.addChildNode(pedestal)
      wrapper.addChildNode(template)

      // Face slightly inward toward the track so they cheer you on!
      let inwardYaw: Float = spec.side < 0 ? 0.55 : -0.55
      wrapper.eulerAngles = SCNVector3(0, inwardYaw, 0)
      bgRoot.addChildNode(wrapper)

      bgProps.append(BackgroundProp(
        node: wrapper,
        side: spec.side,
        slotIndex: idx,
        baseYaw: inwardYaw
      ))
    }
  }

  private func makeCloudPedestal(tint: UIColor) -> SCNNode {
    let group = SCNNode()

    let disc = SCNCylinder(radius: 0.92, height: 0.22)
    let discMat = SCNMaterial()
    discMat.diffuse.contents = tint
    discMat.lightingModel = .lambert
    disc.materials = [discMat]
    let discNode = SCNNode(geometry: disc)
    discNode.position = SCNVector3(0, -0.11, 0)
    group.addChildNode(discNode)

    let cloudMat = SCNMaterial()
    cloudMat.diffuse.contents = UIColor(red: 1.0, green: 0.99, blue: 1.0, alpha: 1.0)
    cloudMat.lightingModel = .lambert
    let puffOffsets: [(Float, Float, Float, CGFloat)] = [
      (-0.62, -0.26, 0.25, 0.36),
      (0.62, -0.26, 0.25, 0.36),
      (0.0, -0.30, 0.45, 0.42),
      (-0.35, -0.32, -0.35, 0.38),
      (0.35, -0.32, -0.35, 0.38),
    ]
    for (px, py, pz, r) in puffOffsets {
      let sph = SCNSphere(radius: r)
      sph.materials = [cloudMat]
      let n = SCNNode(geometry: sph)
      n.position = SCNVector3(px, py, pz)
      group.addChildNode(n)
    }

    return group
  }

  private func loadNormalizedModel(assetName: String, targetMaxDim: Float, baseYaw: Float) -> SCNNode? {
    let assetKey = FlutterDartProject.lookupKey(forAsset: "assets/models/\(assetName).usdz")
    guard let path = Bundle.main.path(forResource: assetKey, ofType: nil) else {
      return nil
    }
    let url = URL(fileURLWithPath: path)
    let mdlAsset = MDLAsset(url: url)
    mdlAsset.loadTextures()
    let loadedScene = SCNScene(mdlAsset: mdlAsset)

    let container = SCNNode()
    let inner = SCNNode()
    for child in loadedScene.rootNode.childNodes {
      inner.addChildNode(child)
    }

    applyCelShading(to: inner)

    let (mn, mx) = inner.boundingBox
    let dx = max(0.001, mx.x - mn.x)
    let dy = max(0.001, mx.y - mn.y)
    let refDim = max(dy, dx * 0.72)
    let s = targetMaxDim / refDim

    let pivot = SCNNode()
    inner.scale = SCNVector3(s, s, s)
    inner.position = SCNVector3(
      -(mn.x + mx.x) * 0.5 * s,
      -mn.y * s,
      -(mn.z + mx.z) * 0.5 * s
    )
    pivot.addChildNode(inner)
    pivot.eulerAngles = SCNVector3(0, baseYaw, 0)
    container.addChildNode(pivot)
    return container
  }

  private func loadCharacter(_ id: String) {
    if activeCharacterId == id && activeModelNode != nil { return }
    activeCharacterId = id
    activeModelNode?.removeFromParentNode()

    if let cached = modelCache[id] {
      characterAnchor.addChildNode(cached)
      activeModelNode = cached
      return
    }

    let targetHeight: Float
    let baseYaw: Float
    switch id {
    case "cinnamoroll":
      targetHeight = 0.62
      baseYaw = 0.0
    case "pompompurin":
      targetHeight = 0.88
      baseYaw = -Float.pi / 2.0
    case "pochacco":
      targetHeight = 0.96
      baseYaw = 0.0
    default:
      targetHeight = 0.88
      baseYaw = 0.0
    }

    let assetKey = FlutterDartProject.lookupKey(forAsset: "assets/models/\(id).usdz")
    guard let path = Bundle.main.path(forResource: assetKey, ofType: nil) else {
      return
    }
    let url = URL(fileURLWithPath: path)
    let mdlAsset = MDLAsset(url: url)
    mdlAsset.loadTextures()
    let loadedScene = SCNScene(mdlAsset: mdlAsset)

    let container = SCNNode()
    let inner = SCNNode()
    for child in loadedScene.rootNode.childNodes {
      inner.addChildNode(child)
    }

    applyCelShading(to: inner)

    let (mn, mx) = inner.boundingBox
    let dy = max(0.001, mx.y - mn.y)
    let s = targetHeight / dy
    let pivot = SCNNode()
    inner.scale = SCNVector3(s, s, s)
    inner.position = SCNVector3(
      -(mn.x + mx.x) * 0.5 * s,
      -mn.y * s,
      -(mn.z + mx.z) * 0.5 * s
    )
    pivot.addChildNode(inner)
    pivot.eulerAngles = SCNVector3(0, baseYaw, 0)

    container.addChildNode(pivot)
    modelCache[id] = container
    characterAnchor.addChildNode(container)
    activeModelNode = container
  }

  private func applyCelShading(to node: SCNNode) {
    if let geom = node.geometry {
      for mat in geom.materials {
        mat.lightingModel = .lambert
        mat.roughness.contents = 0.85
        mat.shaderModifiers = [
          .lightingModel: """
          float ndl = max(0.0, dot(_surface.normal, _light.direction));
          float cel = smoothstep(0.18, 0.28, ndl) * 0.62 + 0.38;
          _lightingContribution.diffuse += cel * _light.intensity.rgb;
          """
        ]
      }
    }
    for child in node.childNodes {
      applyCelShading(to: child)
    }
  }

  private func applyState(_ args: [String: Any]) {
    if let charId = args["character"] as? String {
      loadCharacter(charId)
    }

    let laneX = Float((args["laneX"] as? Double) ?? 0.0)
    let laneTilt = Float((args["laneTilt"] as? Double) ?? 0.0)
    let jumpY = Float((args["jumpY"] as? Double) ?? 0.0)
    let isSliding = (args["isSliding"] as? Bool) ?? false
    let runPhase = Float((args["runPhase"] as? Double) ?? 0.0)
    let trackScroll = Float((args["trackScroll"] as? Double) ?? 0.0)
    let chaserProximity = Float((args["chaserProximity"] as? Double) ?? 0.0)
    let isMenu = (args["isMenu"] as? Bool) ?? false

    SCNTransaction.begin()
    SCNTransaction.disableActions = true

    if isMenu {
      chaserAnchor.isHidden = true
      // Face camera on menu with adorable idle bounce & gentle turn
      let idleBounce = abs(sin(runPhase * 0.6)) * 0.12
      characterAnchor.position = SCNVector3(0, 0.95 + idleBounce, 1.4)
      characterAnchor.eulerAngles = SCNVector3(0, sin(runPhase * 0.35) * 0.42, 0)
      characterAnchor.scale = SCNVector3(1.25, 1.25, 1.25)

      // Show Tuxedo Sam, My Melody, and Pompompurin 2 cheering behind on the menu!
      for prop in bgProps {
        if prop.slotIndex < 3 {
          prop.node.isHidden = false
          let menuX: Float = prop.slotIndex == 0 ? -1.85 : (prop.slotIndex == 1 ? 1.85 : 0.0)
          let menuY: Float = prop.slotIndex == 2 ? 2.45 : 1.95
          let menuZ: Float = prop.slotIndex == 2 ? -5.8 : -4.2
          let bob = sin(runPhase * 0.55 + Float(prop.slotIndex) * 1.4) * 0.14
          prop.node.position = SCNVector3(menuX, menuY + bob, menuZ)
          prop.node.eulerAngles = SCNVector3(0, sin(runPhase * 0.3 + Float(prop.slotIndex)) * 0.25, 0)
        } else {
          prop.node.isHidden = true
        }
      }
    } else {
      let airborne = jumpY > 0.03
      let strideSin = sin(runPhase * 1.15)
      let strideCos = cos(runPhase * 1.15)
      let hop = (airborne || isSliding) ? Float(0.0) : abs(strideCos) * 0.16

      let worldX = laneX * 0.86
      let worldY = jumpY * 0.92 + hop

      let sprintYaw = (airborne || isSliding) ? Float(0.0) : strideSin * 0.22
      let waddleRoll = (airborne || isSliding) ? Float(0.0) : strideSin * 0.14
      let bankRoll = max(-0.34, min(0.34, -laneTilt * 0.32))
      let pitch: Float = isSliding
        ? -0.75
        : (airborne ? 0.18 : -0.18 - abs(strideSin) * 0.06)

      characterAnchor.position = SCNVector3(worldX, worldY, 0)
      characterAnchor.eulerAngles = SCNVector3(
        pitch,
        Float.pi + sprintYaw,
        waddleRoll + bankRoll
      )

      if isSliding {
        characterAnchor.scale = SCNVector3(1.12, 0.62, 1.12)
      } else if airborne {
        characterAnchor.scale = SCNVector3(0.96, 1.06, 0.96)
      } else {
        let sq = sin(runPhase * 2.3) * 0.04
        characterAnchor.scale = SCNVector3(1.0 - sq, 1.0 + sq, 1.0 - sq)
      }

      // Show mischievous 3D Chowder Nano villain chasing right behind the runner!
      if chaserProximity > 0.04 {
        chaserAnchor.isHidden = false
        let prox = max(0.0, min(1.0, chaserProximity))
        let chaserZ: Float = 4.6 - prox * 2.85 // closes in from behind camera to right on your heels!
        let chaserHover = 0.22 + abs(sin(runPhase * 1.4)) * 0.22
        chaserAnchor.position = SCNVector3(worldX * 0.92, chaserHover, chaserZ)
        chaserAnchor.eulerAngles = SCNVector3(
          -0.18,
          Float.pi + sin(runPhase * 1.3) * 0.24,
          sin(runPhase * 1.3) * 0.14
        )
        let pulse = 1.0 + sin(runPhase * 2.6) * 0.05
        chaserAnchor.scale = SCNVector3(pulse, pulse, pulse)
      } else {
        chaserAnchor.isHidden = true
      }

      // Scroll all 6 3D background Sanrio friends smoothly past both sides of the bridge!
      let loopSpan: Float = 38.0
      let spacing: Float = loopSpan / Float(max(1, bgProps.count))
      let scrollZ = trackScroll * 0.42
      for prop in bgProps {
        prop.node.isHidden = false
        let raw = (Float(prop.slotIndex) * spacing + scrollZ).truncatingRemainder(dividingBy: loopSpan)
        let zPos = -32.0 + raw // -32 (horizon) -> +6 (past camera)
        let sideX = prop.side * (2.65 + abs(zPos) * 0.06)
        let cheerBob = abs(sin(runPhase * 0.8 + Float(prop.slotIndex) * 1.1)) * 0.20
        prop.node.position = SCNVector3(sideX, 0.55 + cheerBob, zPos)
        prop.node.eulerAngles = SCNVector3(
          0,
          prop.baseYaw + sin(runPhase * 0.4 + Float(prop.slotIndex)) * 0.18,
          0
        )
      }
    }

    SCNTransaction.commit()
  }
}
