type Draw = (rects: ArrayLike<DOMRect>, options?: { color?: string; width?: number }) => SVGElement
export const Overlayer: { highlight: Draw; underline: Draw }
