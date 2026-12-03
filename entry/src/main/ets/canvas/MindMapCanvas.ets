import { createDocument, MindMapDocument, MindMapNode, MindMapPosition } from '../domain/MindMap';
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

@ComponentV2
export struct MindMapCanvas {
  @Param document: MindMapDocument = createDocument();
  @Param selectedNodeId: string = '';
  @Param fitSignal: number = 0;
  @Param focusSignal: number = 0;
  @Param zoomSignal: number = 0;
  @Param appearance: string = 'system';
  @Event onSelect: (id: string) => void = () => {};
  @Event onToggle: (id: string) => void = () => {};
  @Event onZoom: (value: number) => void = () => {};
  @Event onMoveNodes: (positions: Record<string, MindMapPosition>) => void = () => {};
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
  private pressedNodeId: string = '';
  private dragSubtree: Set<string> = new Set<string>();
  private dragStart: Map<string, MindMapPosition> = new Map<string, MindMapPosition>();
  private dragMoved: boolean = false;
  private pinchMapX: number = 0;
  private pinchMapY: number = 0;
  private lastTapTime: number = 0;
  private lastTapX: number = 0;
  private lastTapY: number = 0;
  private hasLastTap: boolean = false;
  private paintQueued: boolean = false;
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
    this.scene = layoutMap(this.document);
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
      this.needsFit = true;
      this.fit(true);
    }
    this.currentDocumentId = this.document.documentId;
    this.paint();
  }

  @Monitor('selectedNodeId')
  refreshSelection(): void { this.rebuildSelectionPath(); this.paint(); }

  @Monitor('fitSignal')
  requestFit(): void { this.fit(); this.paint(); }

  @Monitor('focusSignal')
  requestNodeFocus(): void { this.focusNode(this.selectedNodeId); this.paint(); }

  @Monitor('zoomSignal')
  requestZoom(): void {
    const factor: number = this.zoomSignal > this.previousZoomSignal ? 1.2 : 1 / 1.2;
    this.animateZoomTo(this.clampZoom(this.zoom * factor));
    this.previousZoomSignal = this.zoomSignal;
  }
  private previousZoomSignal: number = 0;

  private fit(preferReadable: boolean = false): void {
    if (this.viewportWidth <= 0 || this.viewportHeight <= 0) { return; }
    const fullZoom: number = Math.max(0.000001, Math.min(1.25, Math.min(this.viewportWidth / this.scene.width,
      this.viewportHeight / this.scene.height) * 0.92));
    if (preferReadable && fullZoom < 0.55 && this.nodeIndex.has(this.document.rootId)) {
      this.focusNode(this.document.rootId, this.document.layout === 'right');
      return;
    }
    this.zoom = fullZoom;
    this.panX = (this.viewportWidth - this.scene.width * this.zoom) / 2;
    this.panY = (this.viewportHeight - this.scene.height * this.zoom) / 2;
    this.needsFit = false;
    this.onZoom(Math.round(this.zoom * 1000) / 10);
  }

  private focusNode(nodeId: string, nearLeft: boolean = false): void {
    if (this.viewportWidth <= 0 || this.viewportHeight <= 0) { return; }
    const node: CanvasNode | undefined = this.nodeIndex.get(nodeId) ?? this.nodeIndex.get(this.document.rootId);
    if (node === undefined) { this.fit(); return; }
    const width: number = node.width;
    const height: number = node.height;
    const centerX: number = node.x + node.width / 2;
    const centerY: number = node.y + node.height / 2;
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

  private beginPan(): void { this.startX = this.panX; this.startY = this.panY; }
  private updatePan(x: number, y: number): void { this.panX = this.startX + x; this.panY = this.startY + y; this.schedulePaint(); }
  private cancelPan(): void { this.panX = this.startX; this.panY = this.startY; this.paint(); }
  private beginPinch(anchorX: number, anchorY: number): void {
    this.startZoom = this.zoom;
    this.pinchPanX = this.panX;
    this.pinchPanY = this.panY;
    this.pinchMapX = (anchorX - this.panX) / this.zoom;
    this.pinchMapY = (anchorY - this.panY) / this.zoom;
  }
  private updatePinch(scale: number, centerX: number, centerY: number): void {
    const next: number = this.clampZoom(this.startZoom * scale);
    this.zoom = next;
    this.panX = centerX - this.pinchMapX * next;
    this.panY = centerY - this.pinchMapY * next;
    this.onZoom(Math.round(next * 1000) / 10);
    this.schedulePaint();
  }
  private cancelPinch(): void {
    this.zoom = this.startZoom; this.panX = this.pinchPanX; this.panY = this.pinchPanY;
    this.onZoom(Math.round(this.zoom * 1000) / 10); this.paint();
  }

  private clampZoom(value: number): number {
    return Math.max(0.001, Math.min(3, value));
  }

  private setZoomAt(value: number, anchorX: number, anchorY: number): void {
    const next: number = this.clampZoom(value);
    const ratio: number = next / this.zoom;
    this.panX = anchorX - (anchorX - this.panX) * ratio;
    this.panY = anchorY - (anchorY - this.panY) * ratio;
    this.zoom = next;
    this.onZoom(Math.round(next * 1000) / 10);
    this.schedulePaint();
  }

  private setZoom(value: number): void {
    this.setZoomAt(value, this.viewportWidth / 2, this.viewportHeight / 2);
  }

  private animateZoomTo(target: number): void {
    const start: number = this.zoom;
    const began: number = Date.now();
    const anchorX: number = this.viewportWidth / 2;
    const anchorY: number = this.viewportHeight / 2;
    const step = (): void => {
      const progress: number = Math.min(1, (Date.now() - began) / 180);
      const eased: number = 1 - Math.pow(1 - progress, 3);
      this.setZoomAt(start + (target - start) * eased, anchorX, anchorY);
      if (progress < 1) { setTimeout(step, 16); }
    };
    step();
  }

  private doubleTapZoom(x: number, y: number): void {
    if (this.zoom < 2 - 1e-9) {
      this.setZoomAt(2, x, y);
    } else {
      this.needsFit = true;
      this.fit();
      this.paint();
    }
  }

  private handleTap(x: number, y: number): void {
    const now: number = Date.now();
    if (this.hasLastTap && now - this.lastTapTime <= 320 &&
      Math.abs(x - this.lastTapX) <= 24 && Math.abs(y - this.lastTapY) <= 24) {
      this.hasLastTap = false;
      this.doubleTapZoom(x, y);
      return;
    }
    this.hasLastTap = true;
    this.lastTapTime = now;
    this.lastTapX = x;
    this.lastTapY = y;
    this.selectAt(x, y);
  }

  private gesturePoint(event: GestureEvent): { x: number; y: number } {
    const fingers = event.fingerList;
    if (fingers !== undefined && fingers.length > 0) {
      return { x: fingers[0].localX, y: fingers[0].localY };
    }
    return { x: this.viewportWidth / 2, y: this.viewportHeight / 2 };
  }

  private gestureCenter(event: GestureEvent): { x: number; y: number } {
    const fingers = event.fingerList;
    if (fingers !== undefined && fingers.length > 0) {
      let x: number = 0;
      let y: number = 0;
      for (let index: number = 0; index < fingers.length; index++) {
        x += fingers[index].localX;
        y += fingers[index].localY;
      }
      return { x: x / fingers.length, y: y / fingers.length };
    }
    return { x: this.viewportWidth / 2, y: this.viewportHeight / 2 };
  }

  private hitNodeAt(x: number, y: number): CanvasNode | undefined {
    const mapX: number = (x - this.panX) / this.zoom;
    const mapY: number = (y - this.panY) / this.zoom;
    return this.scene.nodes.find((node: CanvasNode) => mapX >= node.x - 8 && mapX <= node.x + node.width + 8 &&
      mapY >= node.y - 8 && mapY <= node.y + node.height + 8);
  }

  private subtreeOf(nodeId: string): Set<string> {
    const ids: Set<string> = new Set<string>();
    ids.add(nodeId);
    let changed: boolean = true;
    while (changed) {
      changed = false;
      this.document.nodes.forEach((node: MindMapNode) => {
        if (ids.has(node.parentId) && !ids.has(node.id)) { ids.add(node.id); changed = true; }
      });
    }
    return ids;
  }

  beginNodeDragAt(x: number, y: number): boolean {
    const node: CanvasNode | undefined = this.hitNodeAt(x, y);
    if (node === undefined) { return false; }
    this.pressedNodeId = node.id;
    this.onSelect(node.id);
    this.dragSubtree = this.subtreeOf(node.id);
    this.dragStart = new Map<string, MindMapPosition>();
    this.scene.nodes.forEach((item: CanvasNode) => { this.dragStart.set(item.id, { x: item.x, y: item.y }); });
    this.dragMoved = false;
    return true;
  }

  updateNodeDrag(offsetX: number, offsetY: number): void {
    if (this.pressedNodeId === '') { return; }
    const dx: number = offsetX / this.zoom;
    const dy: number = offsetY / this.zoom;
    if (Math.abs(dx) > 0.01 || Math.abs(dy) > 0.01) { this.dragMoved = true; }
    const previous: Map<string, MindMapPosition> = new Map<string, MindMapPosition>();
    this.scene.nodes.forEach((node: CanvasNode) => { previous.set(node.id, { x: node.x, y: node.y }); });
    this.scene.nodes.forEach((node: CanvasNode) => {
      const start: MindMapPosition | undefined = this.dragStart.get(node.id);
      if (start === undefined) { return; }
      if (this.dragSubtree.has(node.id)) {
        node.x = start.x + dx;
        node.y = start.y + dy;
      } else {
        node.x = start.x;
        node.y = start.y;
      }
    });
    this.pushNeighbours();
    this.scene.nodes.forEach((node: CanvasNode) => {
      if (this.dragSubtree.has(node.id)) { return; }
      const from: MindMapPosition | undefined = previous.get(node.id);
      if (from === undefined) { return; }
      node.x = from.x + (node.x - from.x) * 0.35;
      node.y = from.y + (node.y - from.y) * 0.35;
    });
    this.schedulePaint();
  }

  // Neighbours slide away while the finger is still down, instead of jumping on release.
  private pushNeighbours(): void {
    const dragged: CanvasNode | undefined = this.nodeIndex.get(this.pressedNodeId);
    if (dragged === undefined) { return; }
    const gap: number = 12;
    this.scene.nodes.forEach((node: CanvasNode) => {
      if (this.dragSubtree.has(node.id)) { return; }
      const overlapX: number = (dragged.width + node.width) / 2 + gap -
        Math.abs((dragged.x + dragged.width / 2) - (node.x + node.width / 2));
      const overlapY: number = (dragged.height + node.height) / 2 + gap -
        Math.abs((dragged.y + dragged.height / 2) - (node.y + node.height / 2));
      if (overlapX <= 0 || overlapY <= 0) { return; }
      if (overlapX < overlapY) {
        node.x += node.x + node.width / 2 >= dragged.x + dragged.width / 2 ? overlapX : -overlapX;
      } else {
        node.y += node.y + node.height / 2 >= dragged.y + dragged.height / 2 ? overlapY : -overlapY;
      }
    });
  }

  endNodeDrag(): Record<string, MindMapPosition> | null {
    if (this.pressedNodeId === '') { return null; }
    const moved: boolean = this.dragMoved;
    const positions: Record<string, MindMapPosition> = {};
    if (moved) {
      this.scene.nodes.forEach((node: CanvasNode) => {
        positions[node.id] = { x: Math.round(node.x), y: Math.round(node.y) };
      });
    }
    this.pressedNodeId = '';
    this.dragSubtree.clear();
    this.dragStart.clear();
    this.dragMoved = false;
    return moved ? positions : null;
  }

  private cancelNodeDrag(): void {
    if (this.pressedNodeId === '') { return; }
    this.pressedNodeId = '';
    this.dragSubtree.clear();
    this.dragStart.clear();
    this.dragMoved = false;
    this.rebuildScene();
    this.paint();
  }

  private schedulePaint(): void {
    if (this.paintQueued) { return; }
    this.paintQueued = true;
    setTimeout((): void => { this.paintQueued = false; this.paint(); }, 0);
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
    this.paint2D(ctx, palette);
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
      const lifted: boolean = selected || this.pressedNodeId === node.id;
      ctx.shadowColor = palette.dark ? 'rgba(0,0,0,0.55)' : 'rgba(16,17,20,0.16)';
      ctx.shadowBlur = lifted ? 12 : 7;
      ctx.shadowOffsetY = lifted ? 6 : 3;
      ctx.beginPath();
      ctx.roundRect(node.x, node.y, node.width, node.height, 14);
      ctx.fill();
      ctx.shadowColor = 'transparent';
      ctx.shadowBlur = 0;
      ctx.shadowOffsetY = 0;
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
      .accessibilityText('思维导图画布。单指拖动节点，空白处平移；双指缩放或平移；双击放大；点击节点选中。')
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
        PinchGesture().onActionStart((event: GestureEvent) => {
          const center = this.gestureCenter(event);
          this.beginPinch(center.x, center.y);
        })
          .onActionUpdate((event: GestureEvent) => {
            const center = this.gestureCenter(event);
            this.updatePinch(event.scale, center.x, center.y);
          })
          .onActionCancel(() => { this.cancelPinch(); }),
        PanGesture({ fingers: 1, distance: 5 })
          .onActionStart((event: GestureEvent) => {
            const point = this.gesturePoint(event);
            if (!this.beginNodeDragAt(point.x, point.y)) { this.beginPan(); }
          })
          .onActionUpdate((event: GestureEvent) => {
            if (this.pressedNodeId !== '') { this.updateNodeDrag(event.offsetX, event.offsetY); }
            else { this.updatePan(event.offsetX, event.offsetY); }
          })
          .onActionEnd(() => {
            const positions = this.endNodeDrag();
            if (positions !== null) { this.onMoveNodes(positions); }
          })
          .onActionCancel(() => {
            if (this.pressedNodeId !== '') { this.cancelNodeDrag(); } else { this.cancelPan(); }
          }),
        PanGesture({ fingers: 2, distance: 5 }).onActionStart(() => { this.beginPan(); })
          .onActionUpdate((event: GestureEvent) => { this.updatePan(event.offsetX, event.offsetY); })
          .onActionCancel(() => { this.cancelPan(); }),
        TapGesture().onAction((event: GestureEvent) => {
          if (event.fingerList.length > 0) { this.handleTap(event.fingerList[0].localX, event.fingerList[0].localY); }
        })
      ))
  }
}
