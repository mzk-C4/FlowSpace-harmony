import { createDocument, MindMapDocument } from '../domain/MindMap';
import { CanvasNode, layoutMap, MapScene } from './MapLayout';
import { ColorMetrics } from '@kit.ArkUI';
import { EnvironmentCallback, Configuration, AbilityConstant, ConfigurationConstant } from '@kit.AbilityKit';
import common from '@ohos.app.ability.common';

interface CanvasPalette {
  surface: string;
  text: string;
  border: string;
  accent: string;
  onAccent: string;
  soft: string;
  connector: string;
  grid: string;
  dark: boolean;
}

interface Projection {
  cx: number;
  cy: number;
  rotation: number[];
  distance: number;
  depthStep: number;
}

const DEFAULT_YAW: number = -0.35;
const DEFAULT_PITCH: number = 0.35;
const ROTATE_PER_PIXEL: number = 0.006;

function multiplyMatrix(a: number[], b: number[]): number[] {
  const result: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0];
  for (let row: number = 0; row < 3; row++) {
    for (let column: number = 0; column < 3; column++) {
      result[row * 3 + column] = a[row * 3] * b[column] +
        a[row * 3 + 1] * b[3 + column] + a[row * 3 + 2] * b[6 + column];
    }
  }
  return result;
}

function axisAngleMatrix(axisX: number, axisY: number, axisZ: number, angle: number): number[] {
  const length: number = Math.sqrt(axisX * axisX + axisY * axisY + axisZ * axisZ);
  if (length < 1e-9) { return [1, 0, 0, 0, 1, 0, 0, 0, 1]; }
  const x: number = axisX / length;
  const y: number = axisY / length;
  const z: number = axisZ / length;
  const c: number = Math.cos(angle);
  const s: number = Math.sin(angle);
  const t: number = 1 - c;
  return [
    t * x * x + c, t * x * y - s * z, t * x * z + s * y,
    t * x * y + s * z, t * y * y + c, t * y * z - s * x,
    t * x * z - s * y, t * y * z + s * x, t * z * z + c
  ];
}

function orientationMatrix(yaw: number, pitch: number): number[] {
  return multiplyMatrix(axisAngleMatrix(1, 0, 0, pitch), axisAngleMatrix(0, 1, 0, yaw));
}

function defaultOrientation(): number[] {
  return orientationMatrix(DEFAULT_YAW, DEFAULT_PITCH);
}

interface ProjectedNode {
  node: CanvasNode;
  x: number;
  y: number;
  width: number;
  height: number;
  scale: number;
  z: number;
}

interface ProjectedBounds {
  minX: number;
  minY: number;
  width: number;
  height: number;
}

@ComponentV2
export struct MindMapCanvas {
  @Param document: MindMapDocument = createDocument();
  @Param selectedNodeId: string = '';
  @Param fitSignal: number = 0;
  @Param focusSignal: number = 0;
  @Param zoomSignal: number = 0;
  @Param appearance: string = 'system';
  @Param viewMode: string = '2d';
  @Param resetViewSignal: number = 0;
  @Event onSelect: (id: string) => void = () => {};
  @Event onToggle: (id: string) => void = () => {};
  @Event onZoom: (value: number) => void = () => {};
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private scene: MapScene = { nodes: [], width: 240, height: 120 };
  private nodeIndex: Map<string, CanvasNode> = new Map<string, CanvasNode>();
  private selectedPath: Set<string> = new Set<string>();
  private palette: CanvasPalette | null = null;
  private needsFit: boolean = true;
  private applicationContext: common.ApplicationContext | null = null;
  private environmentId: number = -1;
  private paintTimer: number = -1;
  private pinchPanX: number = 0;
  private pinchPanY: number = 0;
  private viewportWidth: number = 0;
  private viewportHeight: number = 0;
  private zoom: number = 1;
  private panX: number = 0;
  private panY: number = 0;
  private rotation: number[] = defaultOrientation();
  private rotateStart: number[] = defaultOrientation();
  private startX: number = 0;
  private startY: number = 0;
  private startZoom: number = 1;
  private ready: boolean = false;
  private currentDocumentId: string = '';

  private environmentCallback: EnvironmentCallback = {
    onConfigurationUpdated: (_configuration: Configuration): void => { this.refreshAppearance(); },
    onMemoryLevel: (_level: AbilityConstant.MemoryLevel): void => {}
  };

  aboutToAppear(): void {
    if (this.environmentId >= 0) return;
    const context: common.ApplicationContext | undefined = this.getUIContext().getHostContext()?.getApplicationContext();
    if (context !== undefined) {
      this.applicationContext = context;
      this.environmentId = context.on('environment', this.environmentCallback);
    }
    this.refreshAppearance();
  }

  aboutToDisappear(): void {
    if (this.paintTimer >= 0) { clearTimeout(this.paintTimer); this.paintTimer = -1; }
    if (this.applicationContext !== null && this.environmentId >= 0) {
      this.applicationContext.off('environment', this.environmentId).catch((): void => {});
    }
    this.environmentId = -1;
    this.applicationContext = null;
  }

  onWillApplyTheme(_theme: Theme): void { this.refreshAppearance(); }

  @Monitor('appearance')
  refreshAppearance(): void {
    this.palette = null;
    if (this.paintTimer >= 0) clearTimeout(this.paintTimer);
    // Resolve semantic resources after the host has applied the new color mode.
    this.paintTimer = setTimeout((): void => { this.paintTimer = -1; this.palette = null; this.paint(); }, 0);
  }

  private rebuildScene(): void {
    this.scene = layoutMap(this.document, this.viewMode === '3d' ? 'center' : this.document.layout);
    this.nodeIndex = new Map<string, CanvasNode>();
    this.scene.nodes.forEach((node: CanvasNode): void => { this.nodeIndex.set(node.id, node); });
    this.rebuildSelectionPath();
  }

  // Selection feedback covers the whole branch, not a single box: root → selected node.
  private rebuildSelectionPath(): void {
    const path: Set<string> = new Set<string>();
    let current: CanvasNode | undefined = this.nodeIndex.get(this.selectedNodeId);
    for (let depth: number = 0; current !== undefined && depth < 9; depth++) {
      path.add(current.id);
      if (current.parentId === '') { break; }
      current = this.nodeIndex.get(current.parentId);
    }
    this.selectedPath = path;
  }

  // A real perspective camera orbiting the tree. Cards stay upright as
  // billboards; their anchor point and size follow the trackball orientation
  // and depth.
  private projection(): Projection {
    const size: number = Math.max(1, this.scene.width, this.scene.height);
    return { cx: this.scene.width / 2, cy: this.scene.height / 2, rotation: this.rotation,
      distance: Math.max(2200, size * 2 + 1000), depthStep: 70 };
  }

  private projectNode(node: CanvasNode, projection: Projection = this.projection()): ProjectedNode {
    // Fan the tree outward by level before rotating, so perspective shifts
    // do not collapse a parent and its children into the same screen area.
    const fan: number = 1 + Math.min(0.5, node.depth * 0.15);
    const x: number = (node.x + node.width / 2 - projection.cx) * fan;
    const y: number = (node.y + node.height / 2 - projection.cy) * fan;
    const z: number = node.depth * projection.depthStep;
    const m: number[] = projection.rotation;
    const rx: number = m[0] * x + m[1] * y + m[2] * z;
    const ry: number = m[3] * x + m[4] * y + m[5] * z;
    const rz: number = m[6] * x + m[7] * y + m[8] * z;
    const scale: number = Math.max(0.2, Math.min(2.5, projection.distance / (projection.distance + rz)));
    return { node: node, x: rx * scale, y: ry * scale, width: node.width * scale,
      height: node.height * scale, scale: scale, z: rz };
  }

  private projectedBounds(): ProjectedBounds {
    const projection: Projection = this.projection();
    let minX: number = Infinity;
    let minY: number = Infinity;
    let maxX: number = -Infinity;
    let maxY: number = -Infinity;
    this.scene.nodes.forEach((node: CanvasNode): void => {
      const item: ProjectedNode = this.projectNode(node, projection);
      minX = Math.min(minX, item.x - item.width / 2);
      minY = Math.min(minY, item.y - item.height / 2);
      maxX = Math.max(maxX, item.x + item.width / 2);
      maxY = Math.max(maxY, item.y + item.height / 2);
    });
    if (!Number.isFinite(minX) || !Number.isFinite(minY)) {
      return { minX: 0, minY: 0, width: Math.max(1, this.scene.width), height: Math.max(1, this.scene.height) };
    }
    return { minX: minX, minY: minY, width: Math.max(1, maxX - minX), height: Math.max(1, maxY - minY) };
  }

  private shade(hex: string, factor: number): string {
    if (!/^#[0-9a-fA-F]{6}$/.test(hex)) { return hex; }
    const value: number = parseInt(hex.slice(1), 16);
    const red: number = Math.round(((value >> 16) & 255) * factor);
    const green: number = Math.round(((value >> 8) & 255) * factor);
    const blue: number = Math.round((value & 255) * factor);
    return '#' + ((red << 16) | (green << 8) | blue).toString(16).padStart(6, '0');
  }

  @Monitor('document')
  refreshDocument(): void {
    this.rebuildScene();
    if (this.currentDocumentId !== this.document.documentId) {
      this.resetRotation();
      this.needsFit = true;
      this.fit(true);
    }
    this.currentDocumentId = this.document.documentId;
    this.paint();
  }

  @Monitor('selectedNodeId')
  refreshSelection(): void { this.rebuildSelectionPath(); this.paint(); }

  @Monitor('viewMode')
  refreshViewMode(): void {
    this.rebuildScene();
    this.resetRotation();
    this.needsFit = true;
    this.fit();
    this.paint();
  }

  @Monitor('resetViewSignal')
  requestResetView(): void { this.resetView(); }

  @Monitor('fitSignal')
  requestFit(): void { this.fit(); this.paint(); }

  @Monitor('focusSignal')
  requestNodeFocus(): void { this.focusNode(this.selectedNodeId); this.paint(); }

  @Monitor('zoomSignal')
  requestZoom(): void {
    this.setZoom(this.zoom * (this.zoomSignal > this.previousZoomSignal ? 1.2 : 1 / 1.2));
    this.previousZoomSignal = this.zoomSignal;
  }
  private previousZoomSignal: number = 0;

  private fit(preferReadable: boolean = false): void {
    if (this.viewportWidth <= 0 || this.viewportHeight <= 0) { return; }
    const bounds: ProjectedBounds = this.viewMode === '3d' ?
      this.projectedBounds() : { minX: 0, minY: 0, width: this.scene.width, height: this.scene.height };
    const fullZoom: number = Math.max(0.000001, Math.min(1.25, Math.min(this.viewportWidth / bounds.width,
      this.viewportHeight / bounds.height) * 0.92));
    if (preferReadable && this.viewMode === '2d' && fullZoom < 0.55 && this.nodeIndex.has(this.document.rootId)) {
      this.focusNode(this.document.rootId, this.document.layout === 'right');
      return;
    }
    this.zoom = fullZoom;
    this.panX = (this.viewportWidth - bounds.width * this.zoom) / 2 - bounds.minX * this.zoom;
    this.panY = (this.viewportHeight - bounds.height * this.zoom) / 2 - bounds.minY * this.zoom;
    this.needsFit = false;
    this.onZoom(Math.round(this.zoom * 1000) / 10);
  }

  private focusNode(nodeId: string, nearLeft: boolean = false): void {
    if (this.viewportWidth <= 0 || this.viewportHeight <= 0) { return; }
    const node: CanvasNode | undefined = this.nodeIndex.get(nodeId) ?? this.nodeIndex.get(this.document.rootId);
    if (node === undefined) { this.fit(); return; }
    const projected: ProjectedNode | undefined = this.viewMode === '3d' ? this.projectNode(node) : undefined;
    const width: number = projected?.width ?? node.width;
    const height: number = projected?.height ?? node.height;
    const centerX: number = projected?.x ?? (node.x + node.width / 2);
    const centerY: number = projected?.y ?? (node.y + node.height / 2);
    this.zoom = Math.min(1, Math.max(1, this.viewportWidth - 28) / width,
      Math.max(1, this.viewportHeight - 28) / height);
    const anchorX: number = nearLeft ? Math.max(this.viewportWidth * 0.32, width * this.zoom / 2 + 14) :
      this.viewportWidth / 2;
    this.panX = anchorX - centerX * this.zoom;
    this.panY = this.viewportHeight / 2 - centerY * this.zoom;
    this.needsFit = false;
    this.onZoom(Math.round(this.zoom * 1000) / 10);
  }

  private updateViewport(width: number, height: number): void {
    if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) return;
    if (width === this.viewportWidth && height === this.viewportHeight) return;
    const oldWidth: number = this.viewportWidth;
    const oldHeight: number = this.viewportHeight;
    this.viewportWidth = width;
    this.viewportHeight = height;
    if (!this.ready) return;
    if (this.needsFit || oldWidth <= 0 || oldHeight <= 0) this.fit(true);
    else {
      this.panX += (width - oldWidth) / 2;
      this.panY += (height - oldHeight) / 2;
    }
    this.paint();
  }

  private resetRotation(): void {
    this.rotation = defaultOrientation();
  }

  private setOrientation(yaw: number, pitch: number): void {
    this.rotation = orientationMatrix(yaw, pitch);
  }

  private resetView(): void {
    this.resetRotation();
    this.needsFit = true;
    this.fit();
    this.paint();
  }

  private beginRotate(): void {
    this.rotateStart = this.rotation.slice();
  }

  // Trackball: the drag axis lives in camera space, so the map can tumble in
  // any direction without a pitch limit or gimbal-lock pole.
  private updateRotate(dx: number, dy: number): void {
    const length: number = Math.sqrt(dx * dx + dy * dy);
    if (length < 0.001) {
      this.rotation = this.rotateStart.slice();
    } else {
      const delta: number[] = axisAngleMatrix(dy, dx, 0, length * ROTATE_PER_PIXEL);
      this.rotation = multiplyMatrix(delta, this.rotateStart);
    }
    this.paint();
  }

  private cancelRotate(): void {
    this.rotation = this.rotateStart.slice();
    this.paint();
  }

  private beginPan(): void { this.startX = this.panX; this.startY = this.panY; }
  private updatePan(x: number, y: number): void { this.panX = this.startX + x; this.panY = this.startY + y; this.paint(); }
  private cancelPan(): void { this.panX = this.startX; this.panY = this.startY; this.paint(); }
  private beginPinch(): void { this.startZoom = this.zoom; this.pinchPanX = this.panX; this.pinchPanY = this.panY; }
  private cancelPinch(): void {
    this.zoom = this.startZoom; this.panX = this.pinchPanX; this.panY = this.pinchPanY;
    this.onZoom(Math.round(this.zoom * 1000) / 10); this.paint();
  }

  private setZoom(value: number): void {
    const next: number = Math.max(0.000001, Math.min(3, value));
    const ratio: number = next / this.zoom;
    this.panX = this.viewportWidth / 2 - (this.viewportWidth / 2 - this.panX) * ratio;
    this.panY = this.viewportHeight / 2 - (this.viewportHeight / 2 - this.panY) * ratio;
    this.zoom = next;
    this.onZoom(Math.round(next * 1000) / 10);
    this.paint();
  }

  private color(resource: Resource, fallback: string): string {
    try {
      const rgba: ColorMetrics = ColorMetrics.resourceColor(resource);
      if (rgba.alpha > 0 && rgba.red + rgba.green + rgba.blue > 0) {
        return '#' + ((rgba.red << 16) | (rgba.green << 8) | rgba.blue).toString(16).padStart(6, '0');
      }
    } catch (_) { /* The drawing context can attach before the resource theme. */ }
    try {
      const value: number | undefined = this.getUIContext().getHostContext()?.resourceManager.getColorSync(resource);
      if (value !== undefined && Number.isFinite(value) && (value & 0xFFFFFF) !== 0) {
        return '#' + (value & 0xFFFFFF).toString(16).padStart(6, '0');
      }
    } catch (_) {}
    return fallback;
  }

  private paint(): void {
    if (!this.ready) { return; }
    const ctx: CanvasRenderingContext2D = this.context;
    const palette: CanvasPalette = this.getPalette();
    ctx.clearRect(0, 0, this.viewportWidth, this.viewportHeight);
    ctx.save();
    ctx.fillStyle = palette.grid;
    const dotX: number = ((this.panX % 24) + 24) % 24;
    const dotY: number = ((this.panY % 24) + 24) % 24;
    for (let y: number = dotY; y < this.viewportHeight; y += 24) {
      for (let x: number = dotX; x < this.viewportWidth; x += 24) ctx.fillRect(x, y, 1.2, 1.2);
    }
    ctx.translate(this.panX, this.panY);
    ctx.scale(this.zoom, this.zoom);
    if (this.viewMode === '3d') { this.paint3D(ctx, palette); } else { this.paint2D(ctx, palette); }
    ctx.restore();
  }

  private paint2D(ctx: CanvasRenderingContext2D, palette: CanvasPalette): void {
    this.scene.nodes.forEach((node: CanvasNode) => {
      const parent: CanvasNode | undefined = this.nodeIndex.get(node.parentId);
      if (!parent) { return; }
      const onBranch: boolean = this.selectedPath.has(node.id) && this.selectedPath.has(parent.id);
      ctx.strokeStyle = onBranch ? palette.accent : palette.connector;
      ctx.lineWidth = onBranch ? 2.6 : 1.8;
      ctx.beginPath();
      if (this.document.layout === 'down') {
        const x: number = parent.x + parent.width / 2;
        const y: number = parent.y + parent.height;
        ctx.moveTo(x, y);
        ctx.bezierCurveTo(x, y + 20, node.x + node.width / 2, node.y - 20, node.x + node.width / 2, node.y);
      } else {
        const x: number = parent.x + parent.width;
        const y: number = parent.y + parent.height / 2;
        ctx.moveTo(x, y);
        ctx.bezierCurveTo(x + 15, y, node.x - 15, node.y + node.height / 2, node.x, node.y + node.height / 2);
      }
      ctx.stroke();
    });
    this.scene.nodes.forEach((node: CanvasNode) => {
      const selected: boolean = node.id === this.selectedNodeId;
      const onBranch: boolean = this.selectedPath.has(node.id);
      const isRoot: boolean = node.depth === 0;
      ctx.fillStyle = isRoot ? palette.accent : selected ? palette.soft : palette.surface;
      if (isRoot) {
        ctx.strokeStyle = selected ? palette.onAccent : palette.accent;
        ctx.lineWidth = selected ? 2.5 : 1;
      } else if (selected) {
        ctx.strokeStyle = palette.accent;
        ctx.lineWidth = 2.5;
      } else if (onBranch) {
        ctx.strokeStyle = palette.accent;
        ctx.lineWidth = 1.8;
      } else if (node.depth === 1) {
        // First-level branches carry a light accent edge so depth reads before text does.
        ctx.strokeStyle = palette.accent;
        ctx.lineWidth = 1.2;
      } else {
        ctx.strokeStyle = palette.border;
        ctx.lineWidth = 1;
      }
      ctx.beginPath();
      ctx.roundRect(node.x, node.y, node.width, node.height, 14);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = isRoot ? palette.onAccent : palette.text;
      ctx.font = isRoot ? 'bold 15vp sans-serif' : '15vp sans-serif';
      ctx.textBaseline = 'middle';
      const firstLine: number = node.y + (node.height - (node.lines.length - 1) * 22) / 2;
      node.lines.forEach((line: string, index: number) => ctx.fillText(line, node.x + 15, firstLine + index * 22, node.width - 30));
      if (node.childCount > 0) {
        ctx.fillStyle = palette.accent;
        ctx.beginPath();
        ctx.arc(node.x + node.width, node.y + node.height / 2, 11, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = palette.onAccent;
        ctx.font = node.collapsed ? '10vp sans-serif' : '14vp sans-serif';
        ctx.textAlign = 'center';
        const badge: string = node.collapsed ? (node.hiddenCount > 99 ? '+99' : '+' + (node.hiddenCount || 0)) : '−';
        ctx.fillText(badge, node.x + node.width, node.y + node.height / 2);
        ctx.textAlign = 'left';
      }
    });
  }

  private paint3D(ctx: CanvasRenderingContext2D, palette: CanvasPalette): void {
    const projection: Projection = this.projection();
    const projected: ProjectedNode[] = this.scene.nodes.map((node: CanvasNode) => this.projectNode(node, projection));
    projected.forEach((item: ProjectedNode) => {
      const parent: CanvasNode | undefined = this.nodeIndex.get(item.node.parentId);
      if (!parent) { return; }
      const parentProjected: ProjectedNode = this.projectNode(parent, projection);
      const onBranch: boolean = this.selectedPath.has(item.node.id) && this.selectedPath.has(parent.id);
      const averageScale: number = (item.scale + parentProjected.scale) / 2;
      ctx.strokeStyle = onBranch ? palette.accent : palette.connector;
      ctx.lineWidth = (onBranch ? 2.6 : 1.8) * averageScale;
      ctx.beginPath();
      const leftSide: boolean = item.node.side === 'left';
      const startX: number = leftSide ? parentProjected.x - parentProjected.width / 2
        : parentProjected.x + parentProjected.width / 2;
      const startY: number = parentProjected.y;
      const endX: number = leftSide ? item.x + item.width / 2 : item.x - item.width / 2;
      const endY: number = item.y;
      const middle: number = (startX + endX) / 2;
      ctx.moveTo(startX, startY);
      ctx.bezierCurveTo(middle, startY, middle, endY, endX, endY);
      ctx.stroke();
    });
    this.orderCards(projected).forEach((item: ProjectedNode) => this.paintCard3D(ctx, palette, item));
  }

  private orderCards(items: ProjectedNode[]): ProjectedNode[] {
    return items.sort((a: ProjectedNode, b: ProjectedNode) => {
      const aLayer: number = a.node.id === this.selectedNodeId ? 1 : 0;
      const bLayer: number = b.node.id === this.selectedNodeId ? 1 : 0;
      return aLayer === bLayer ? b.z - a.z : aLayer - bLayer;
    });
  }

  private paintCard3D(ctx: CanvasRenderingContext2D, palette: CanvasPalette, item: ProjectedNode): void {
    const node: CanvasNode = item.node;
    const scale: number = item.scale;
    const x: number = item.x - item.width / 2;
    const y: number = item.y - item.height / 2;
    const radius: number = 14 * scale;
    const lift: number = 10 * scale;
    const selected: boolean = node.id === this.selectedNodeId;
    const onBranch: boolean = this.selectedPath.has(node.id);
    const isRoot: boolean = node.depth === 0;
    ctx.fillStyle = palette.dark ? 'rgba(0, 0, 0, 0.42)' : 'rgba(16, 17, 20, 0.14)';
    ctx.beginPath();
    ctx.roundRect(x + 5 * scale, y + lift + 5 * scale, item.width, item.height, radius);
    ctx.fill();
    const sideFactor: number = isRoot ? 0.72 : palette.dark ? 1.4 : 0.62;
    ctx.fillStyle = this.shade(isRoot ? palette.accent : selected ? palette.soft : palette.surface, sideFactor);
    ctx.beginPath();
    ctx.roundRect(x + lift * 0.55, y + lift, item.width, item.height, radius);
    ctx.fill();
    ctx.fillStyle = isRoot ? palette.accent : selected ? palette.soft : palette.surface;
    if (isRoot) {
      ctx.strokeStyle = selected ? palette.onAccent : palette.accent;
      ctx.lineWidth = (selected ? 2.5 : 1) * scale;
    } else if (selected) {
      ctx.strokeStyle = palette.accent;
      ctx.lineWidth = 2.5 * scale;
    } else if (onBranch) {
      ctx.strokeStyle = palette.accent;
      ctx.lineWidth = 1.8 * scale;
    } else if (node.depth === 1) {
      ctx.strokeStyle = palette.accent;
      ctx.lineWidth = 1.2 * scale;
    } else {
      ctx.strokeStyle = palette.border;
      ctx.lineWidth = 1 * scale;
    }
    ctx.beginPath();
    ctx.roundRect(x, y, item.width, item.height, radius);
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = isRoot ? palette.onAccent : palette.text;
    ctx.font = `${isRoot ? 'bold ' : ''}${Math.max(7, Math.round(15 * scale))}vp sans-serif`;
    ctx.textBaseline = 'middle';
    ctx.textAlign = 'center';
    const lineHeight: number = Math.max(10, 22 * scale);
    const firstLine: number = item.y - (node.lines.length - 1) * lineHeight / 2;
    node.lines.forEach((line: string, index: number) => {
      ctx.fillText(line, item.x, firstLine + index * lineHeight, Math.max(1, item.width - 16 * scale));
    });
    if (node.childCount > 0) {
      const badgeRadius: number = 11 * scale;
      ctx.fillStyle = palette.accent;
      ctx.beginPath();
      ctx.arc(x + item.width, item.y, badgeRadius, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = palette.onAccent;
      ctx.font = `${Math.max(6, Math.round((node.collapsed ? 10 : 14) * scale))}vp sans-serif`;
      const badge: string = node.collapsed ? (node.hiddenCount > 99 ? '+99' : '+' + (node.hiddenCount || 0)) : '−';
      ctx.fillText(badge, x + item.width, item.y);
    }
    ctx.textAlign = 'left';
  }

  private getPalette(): CanvasPalette {
    if (this.palette !== null) return this.palette;
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    const dark: boolean = this.appearance === 'dark' || (this.appearance === 'system' &&
      host?.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    this.palette = {
      surface: this.color($r('app.color.fs_surface'), dark ? '#1C1D22' : '#FFFFFF'),
      text: this.color($r('app.color.fs_text'), dark ? '#F5F5F7' : '#1D1D1F'),
      border: this.color($r('app.color.fs_border'), dark ? '#393B44' : '#DADAE2'),
      accent: this.color($r('app.color.fs_accent'), dark ? '#B1AEFF' : '#5354C7'),
      onAccent: this.color($r('app.color.fs_on_accent'), dark ? '#171630' : '#FFFFFF'),
      soft: this.color($r('app.color.fs_soft'), dark ? '#313046' : '#ECECFA'),
      connector: this.color($r('app.color.fs_connector'), '#81849B'),
      grid: this.color($r('app.color.fs_grid'), dark ? '#2B2D36' : '#DEDFE7'),
      dark: dark
    };
    return this.palette;
  }

  private selectAt(x: number, y: number): void {
    const mapX: number = (x - this.panX) / this.zoom;
    const mapY: number = (y - this.panY) / this.zoom;
    if (this.viewMode === '3d') {
      const projection: Projection = this.projection();
      const items: ProjectedNode[] = this.orderCards(this.scene.nodes.map((node: CanvasNode) =>
        this.projectNode(node, projection)));
      for (let index: number = items.length - 1; index >= 0; index--) {
        const item: ProjectedNode = items[index];
        const left: number = item.x - item.width / 2;
        const top: number = item.y - item.height / 2;
        const padding: number = 8 * item.scale;
        if (mapX >= left - padding && mapX <= left + item.width + 12 * item.scale &&
          mapY >= top - padding && mapY <= top + item.height + padding) {
          this.onSelect(item.node.id);
          const dx: number = mapX - (left + item.width);
          const dy: number = mapY - item.y;
          const radius: number = 12 * item.scale;
          if (item.node.childCount > 0 && dx * dx + dy * dy <= radius * radius) { this.onToggle(item.node.id); }
          return;
        }
      }
      return;
    }
    const hit: CanvasNode | undefined = this.scene.nodes.find((node: CanvasNode) => mapX >= node.x - 8 &&
      mapX <= node.x + node.width + 12 && mapY >= node.y - 8 && mapY <= node.y + node.height + 8);
    if (!hit) { return; }
    this.onSelect(hit.id);
    const dx: number = mapX - hit.x - hit.width;
    const dy: number = mapY - hit.y - hit.height / 2;
    if (hit.childCount > 0 && dx * dx + dy * dy <= 12 * 12) { this.onToggle(hit.id); }
  }

  build() {
    Canvas(this.context)
      .width('100%').height('100%')
      .backgroundColor($r('app.color.fs_bg'))
      .accessibilityText('思维导图画布。2D 单指平移；3D 单指旋转视角；双指平移或缩放；点击节点选中。')
      .onReady(() => {
        this.ready = true;
        this.rebuildScene();
        this.currentDocumentId = this.document.documentId;
        this.updateViewport(this.context.width, this.context.height);
        if (this.needsFit) this.fit(true);
        this.paint();
      })
      .onAreaChange((_old: Area, area: Area) => {
        this.updateViewport(Number(area.width), Number(area.height));
      })
      .gesture(GestureGroup(GestureMode.Exclusive,
        PinchGesture().onActionStart(() => { this.beginPinch(); })
          .onActionUpdate((event: GestureEvent) => { this.setZoom(this.startZoom * event.scale); })
          .onActionCancel(() => { this.cancelPinch(); }),
        PanGesture({ fingers: 1, distance: 5 })
          .onActionStart(() => { if (this.viewMode === '3d') { this.beginRotate(); } else { this.beginPan(); } })
          .onActionUpdate((event: GestureEvent) => {
            if (this.viewMode === '3d') { this.updateRotate(event.offsetX, event.offsetY); }
            else { this.updatePan(event.offsetX, event.offsetY); }
          })
          .onActionCancel(() => { if (this.viewMode === '3d') { this.cancelRotate(); } else { this.cancelPan(); } }),
        PanGesture({ fingers: 2, distance: 5 }).onActionStart(() => { this.beginPan(); })
          .onActionUpdate((event: GestureEvent) => { this.updatePan(event.offsetX, event.offsetY); })
          .onActionCancel(() => { this.cancelPan(); }),
        TapGesture().onAction((event: GestureEvent) => {
          if (event.fingerList.length > 0) { this.selectAt(event.fingerList[0].localX, event.fingerList[0].localY); }
        })
      ))
  }
}
