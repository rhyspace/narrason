import { useRef, type PointerEvent } from "react";
import { CheckCircle, X } from "@phosphor-icons/react";

/** A small drag handle supports both touch and mouse in wrapped chip rows. */
export function OrderedChips({ values, onOrder, onRemove, displayFirst = false }: {
  values: string[]; onOrder: (values: string[]) => void; onRemove: (value: string) => void; displayFirst?: boolean;
}) {
  const root = useRef<HTMLDivElement>(null);
  const drag = useRef<{ value: string; pointer: number; x: number; y: number; original: string[] } | null>(null);
  function move(value: string, target: string) {
    const from = values.indexOf(value), to = values.indexOf(target);
    if (from < 0 || to < 0 || from === to) return;
    const next = [...values]; next.splice(from, 1); next.splice(to, 0, value); onOrder(next);
  }
  function pointerMove(event: PointerEvent<HTMLButtonElement>) {
    const active = drag.current;
    if (!active || active.pointer !== event.pointerId || Math.hypot(event.clientX - active.x, event.clientY - active.y) < 4) return;
    const target = document.elementFromPoint(event.clientX, event.clientY)?.closest<HTMLElement>("[data-chip-value]");
    if (target && root.current?.contains(target)) move(active.value, target.dataset.chipValue!);
  }
  function finish(event: PointerEvent<HTMLButtonElement>, cancel = false) {
    const active = drag.current;
    if (!active || active.pointer !== event.pointerId) return;
    drag.current = null;
    if (cancel) onOrder(active.original);
    if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId);
  }
  return <div className="ordered-chips" ref={root}>
    {values.map((value, index) => <span className="persona-tag" key={value} data-chip-value={value}>
      <button type="button" className="chip-drag-handle" aria-label={`拖动调整${value}的顺序`} title="拖动排序；方向键也可调整"
        onPointerDown={(event) => { if (event.button !== 0) return; event.preventDefault(); event.currentTarget.setPointerCapture(event.pointerId); drag.current = { value, pointer: event.pointerId, x: event.clientX, y: event.clientY, original: [...values] }; }}
        onPointerMove={pointerMove} onPointerUp={(event) => finish(event)} onPointerCancel={(event) => finish(event, true)}
        onLostPointerCapture={(event) => finish(event, true)}
        onKeyDown={(event) => { const offset = ["ArrowLeft", "ArrowUp"].includes(event.key) ? -1 : ["ArrowRight", "ArrowDown"].includes(event.key) ? 1 : 0; if (!offset) return; event.preventDefault(); const target = values[index + offset]; if (target) move(value, target); }}><span aria-hidden="true">⠿</span></button>
      <span className="chip-value">{value}</span>{displayFirst && index === 0 && <CheckCircle className="chip-display-check" size={14} weight="fill" aria-label="显示名字" />}
      <button type="button" title={`删除${value}`} aria-label={`删除${value}`} disabled={displayFirst && values.length === 1} onClick={() => onRemove(value)}><X size={10} weight="bold" /></button>
    </span>)}
  </div>;
}
