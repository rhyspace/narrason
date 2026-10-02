import { useRef, useState, type PointerEvent, type ReactNode } from "react";

/** Pointer capture gives mouse and touch the same direct, handle-based sorting. */
export function PersonaOrderList<T extends { id: string; name: string }>({
  items, enabled, className, onOrder, children,
}: {
  items: T[];
  enabled: boolean;
  className: string;
  onOrder: (ids: string[]) => void;
  children: (item: T, index: number) => ReactNode;
}) {
  const list = useRef<HTMLDivElement>(null);
  const drag = useRef<{ id: string; pointer: number; y: number; ids: string[]; moved: boolean } | null>(null);
  const [preview, setPreview] = useState<string[] | null>(null);
  const ordered = preview ? preview.map((id) => items.find((item) => item.id === id)).filter((item): item is T => !!item) : items;

  function start(event: PointerEvent<HTMLButtonElement>, id: string) {
    if (!enabled || event.button !== 0) return;
    event.preventDefault();
    event.currentTarget.setPointerCapture(event.pointerId);
    drag.current = { id, pointer: event.pointerId, y: event.clientY, ids: items.map((item) => item.id), moved: false };
  }

  function move(event: PointerEvent<HTMLButtonElement>) {
    const current = drag.current;
    if (!current || current.pointer !== event.pointerId) return;
    if (!current.moved && Math.abs(event.clientY - current.y) < 4) return;
    current.moved = true;
    const rows = Array.from(list.current?.querySelectorAll<HTMLElement>("[data-persona-order-id]") ?? []);
    // Compare with insertion gaps, allowing drops above the first or below the last row.
    const gap = rows.findIndex((row) => event.clientY < row.getBoundingClientRect().top + row.getBoundingClientRect().height / 2);
    const insertion = gap === -1 ? rows.length : gap;
    const source = current.ids.indexOf(current.id);
    const destination = insertion - (source < insertion ? 1 : 0);
    if (source !== destination && source >= 0) {
      const ids = [...current.ids];
      ids.splice(source, 1);
      ids.splice(destination, 0, current.id);
      current.ids = ids;
      setPreview(ids);
    }
    // Only the handle suppresses touch scrolling; the rest of the directory still scrolls.
    if (event.clientY < 70) window.scrollBy(0, -18);
    else if (event.clientY > window.innerHeight - 70) window.scrollBy(0, 18);
  }

  function finish(event: PointerEvent<HTMLButtonElement>, cancelled = false) {
    const current = drag.current;
    if (!current || current.pointer !== event.pointerId) return;
    drag.current = null;
    setPreview(null);
    if (!cancelled && current.moved && enabled) onOrder(current.ids);
    if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId);
  }

  return <div ref={list} className={className} aria-label="人物列表">
    {ordered.map((item, index) => <div key={item.id} data-persona-order-id={item.id}
      className={`persona-order-row${preview && drag.current?.id === item.id ? " dragging" : ""}`}>
      {children(item, index)}
      {enabled && <button type="button" className="persona-order-handle" aria-label={`拖动调整${item.name}的顺序`}
        onPointerDown={(event) => start(event, item.id)} onPointerMove={move}
        onPointerUp={(event) => finish(event)} onPointerCancel={(event) => finish(event, true)}
        onLostPointerCapture={(event) => finish(event, true)}
        onKeyDown={(event) => {
          if (event.key !== "ArrowUp" && event.key !== "ArrowDown") return;
          event.preventDefault();
          const destination = index + (event.key === "ArrowUp" ? -1 : 1);
          if (destination < 0 || destination >= items.length) return;
          const ids = items.map((entry) => entry.id);
          ids.splice(index, 1); ids.splice(destination, 0, item.id); onOrder(ids);
        }}><span aria-hidden="true">☰</span></button>}
    </div>)}
  </div>;
}
