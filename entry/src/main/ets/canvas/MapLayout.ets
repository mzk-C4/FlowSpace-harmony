import { MindMapDocument, MindMapNode, MindMapPosition } from '../domain/MindMap';

export interface CanvasNode {
  id: string;
  parentId: string;
  x: number;
  y: number;
  width: number;
  height: number;
  lines: string[];
  collapsed: boolean;
  childCount: number;
  hiddenCount: number;
  depth: number;
  side: string;
}

export interface MapScene {
  nodes: CanvasNode[];
  width: number;
  height: number;
}

export function nodeLines(text: string): string[] {
  const lines: string[] = [];
  // Chinese glyphs use one unit, narrow Latin characters approximately half a unit.
  let line: string = '';
  let units: number = 0;
  for (const char of text) {
    const weight: number = (char.codePointAt(0) as number) > 255 ? 1 : 0.56;
    if (char === '\n' || units + weight > 10) {
      lines.push(line);
      line = '';
      units = 0;
    }
    if (char !== '\n') { line += char; units += weight; }
  }
  if (line.length > 0 || lines.length === 0) { lines.push(line); }
  return lines;
}

interface BoxSize {
  width: number;
  height: number;
  lines: string[];
}

function nodeSize(text: string): BoxSize {
  const lines: string[] = nodeLines(text);
  let widest: number = 0;
  for (const line of lines) {
    let units: number = 0;
    for (const char of line) { units += (char.codePointAt(0) as number) > 255 ? 1 : 0.56; }
    widest = Math.max(widest, units);
  }
  return { width: Math.max(76, Math.ceil(widest * 15) + 30), height: Math.max(50, lines.length * 22 + 28), lines: lines };
}

// The domain tree owns the order. All positions and label measurements belong to the view.
export function layoutMap(doc: MindMapDocument): MapScene {
  const children: Map<string, MindMapNode[]> = new Map<string, MindMapNode[]>();
  const sizes: Map<string, BoxSize> = new Map<string, BoxSize>();
  doc.nodes.forEach((node: MindMapNode) => {
    let list: MindMapNode[] | undefined = children.get(node.parentId);
    if (!list) { list = []; children.set(node.parentId, list); }
    list.push(node);
    sizes.set(node.id, nodeSize(node.text));
  });
  children.forEach((list: MindMapNode[]) => list.sort((a: MindMapNode, b: MindMapNode) => a.order - b.order));
  const root: MindMapNode | undefined = doc.nodes.find((node: MindMapNode) => node.id === doc.rootId);
  if (!root) { return { nodes: [], width: 120, height: 80 }; }
  const hidden: Map<string, number> = countDescendants(children);
  const scene: MapScene = { nodes: [], width: 0, height: 0 };
  const spans: Map<string, number> = new Map<string, number>();
  const down: boolean = doc.layout === 'down';
  measureBranch(root, children, sizes, spans, down, 0);
  placeBranch(root, children, sizes, spans, hidden, scene, down, 16, 16, 0);
  applyFreePositions(doc, scene);
  return scene;
}

// Free placement keeps every saved coordinate visible after the tree lays itself out.
function applyFreePositions(doc: MindMapDocument, scene: MapScene): void {
  const positions: Record<string, MindMapPosition> | undefined = doc.positions;
  if (doc.placement !== 'free' || positions === undefined || scene.nodes.length === 0) { return; }
  let minX: number = Infinity;
  let minY: number = Infinity;
  let maxX: number = -Infinity;
  let maxY: number = -Infinity;
  scene.nodes.forEach((node: CanvasNode) => {
    const position: MindMapPosition | undefined = positions[node.id];
    if (position !== undefined && Number.isFinite(position.x) && Number.isFinite(position.y)) {
      node.x = position.x;
      node.y = position.y;
    }
    minX = Math.min(minX, node.x);
    minY = Math.min(minY, node.y);
    maxX = Math.max(maxX, node.x + node.width);
    maxY = Math.max(maxY, node.y + node.height);
  });
  if (!Number.isFinite(minX) || !Number.isFinite(minY)) { return; }
  const shiftX: number = minX < 0 ? 16 - minX : 0;
  const shiftY: number = minY < 0 ? 16 - minY : 0;
  scene.nodes.forEach((node: CanvasNode) => { node.x += shiftX; node.y += shiftY; });
  scene.width = Math.max(1, maxX + shiftX + 16);
  scene.height = Math.max(1, maxY + shiftY + 16);
}

// Collapsed branches advertise how much content sits behind the disclosure badge.
function countDescendants(children: Map<string, MindMapNode[]>): Map<string, number> {
  const counts: Map<string, number> = new Map<string, number>();
  const count = (id: string): number => {
    const cached: number | undefined = counts.get(id);
    if (cached !== undefined) { return cached; }
    counts.set(id, 0);
    let total: number = 0;
    (children.get(id) || []).forEach((child: MindMapNode) => { total += 1 + count(child.id); });
    counts.set(id, total);
    return total;
  };
  children.forEach((_list: MindMapNode[], id: string) => { count(id); });
  return counts;
}

function measureBranch(node: MindMapNode, children: Map<string, MindMapNode[]>, sizes: Map<string, BoxSize>,
  spans: Map<string, number>, down: boolean, depth: number): number {
  const box: BoxSize = sizes.get(node.id) as BoxSize;
  const list: MindMapNode[] = node.collapsed || depth >= 8 ? [] : children.get(node.id) || [];
  let total: number = 0;
  list.forEach((child: MindMapNode) => { total += measureBranch(child, children, sizes, spans, down, depth + 1) + 16; });
  const span: number = Math.max(down ? box.width : box.height, total - 16);
  spans.set(node.id, span);
  return span;
}

function placeBranch(node: MindMapNode, children: Map<string, MindMapNode[]>, sizes: Map<string, BoxSize>,
  spans: Map<string, number>, hidden: Map<string, number>, scene: MapScene, down: boolean,
  axis: number, cross: number, depth: number): void {
  const size: BoxSize = sizes.get(node.id) as BoxSize;
  const span: number = spans.get(node.id) as number;
  const allChildren: MindMapNode[] = children.get(node.id) || [];
  const box: CanvasNode = { id: node.id, parentId: node.parentId,
    x: down ? cross + (span - size.width) / 2 : axis, y: down ? axis : cross + (span - size.height) / 2,
    width: size.width, height: size.height, lines: size.lines, collapsed: node.collapsed,
    childCount: allChildren.length, hiddenCount: node.collapsed ? (hidden.get(node.id) || 0) : 0,
    depth: depth, side: '' };
  scene.nodes.push(box);
  scene.width = Math.max(scene.width, box.x + box.width + 16);
  scene.height = Math.max(scene.height, box.y + box.height + 16);
  if (node.collapsed || depth >= 8) { return; }
  let cursor: number = cross;
  allChildren.forEach((child: MindMapNode) => {
    placeBranch(child, children, sizes, spans, hidden, scene, down,
      axis + (down ? size.height + 40 : size.width + 30), cursor, depth + 1);
    cursor += (spans.get(child.id) as number) + 16;
  });
}
