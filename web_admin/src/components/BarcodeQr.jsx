import React, { useEffect, useRef } from 'react';
import JsBarcode from 'jsbarcode';
import QRCode from 'qrcode';

export function BarcodeSvg({ value, height = 46 }) {
  const svgRef = useRef(null);

  useEffect(() => {
    if (!svgRef.current || !value) return;
    try {
      JsBarcode(svgRef.current, String(value), {
        format: 'CODE128',
        lineColor: '#000000',
        width: 1.8,
        height,
        displayValue: true,
        fontSize: 12,
        margin: 4,
      });
    } catch {
      // Fallback if unsupported characters
    }
  }, [value, height]);

  if (!value) return null;
  return <svg ref={svgRef} style={{ maxWidth: '100%' }} />;
}

export function QrCanvas({ value, size = 110 }) {
  const canvasRef = useRef(null);

  useEffect(() => {
    if (!canvasRef.current || !value) return;
    QRCode.toCanvas(canvasRef.current, String(value), {
      width: size,
      margin: 1,
    }).catch(() => {});
  }, [value, size]);

  if (!value) return null;
  return <canvas ref={canvasRef} />;
}
