import Foundation

func htmlDocument(definition: String) -> String {
    let definitionJSON = jsonString(definition)

    return """
    <!doctype html>
    <html>
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <style>
        :root {
          color-scheme: light dark;
          --background: #f4f2fa;
          --surface: #fdfcfe;
          --text: #1e1533;
          --muted: #5b4d78;
          --line: #dcd4ee;
          --dot: rgba(88, 62, 140, 0.16);
          --accent: #5b21b6;
          --shadow: rgba(45, 25, 85, 0.14);
        }

        @media (prefers-color-scheme: dark) {
          :root {
            --background: #16101f;
            --surface: #221a30;
            --text: #f0e8ff;
            --muted: #b8a8d9;
            --line: #3d3258;
            --dot: rgba(196, 181, 253, 0.12);
            --accent: #a78bfa;
            --shadow: rgba(0, 0, 0, 0.4);
          }
        }

        html,
        body {
          width: 100%;
          height: 100%;
          margin: 0;
          overflow: hidden;
          background: var(--background);
          color: var(--text);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", Helvetica, Arial, sans-serif;
        }

        #surface {
          position: fixed;
          inset: 0;
          overflow: hidden;
          background-color: var(--background);
          background-image: radial-gradient(circle, var(--dot) 1px, transparent 1.25px);
          background-position: 0 0;
          background-size: 24px 24px;
          cursor: grab;
          user-select: none;
          touch-action: none;
        }

        #surface:active {
          cursor: grabbing;
        }

        #content {
          position: absolute;
          top: 0;
          left: 0;
          transform-origin: 0 0;
          will-change: transform;
        }

        #diagram {
          display: inline-block;
          min-width: 0;
          min-height: 0;
          padding: 0;
          border: 0;
          background: transparent;
          box-shadow: none;
        }

        #diagram svg {
          display: block;
          max-width: none;
          overflow: visible;
          shape-rendering: geometricPrecision;
          text-rendering: geometricPrecision;
        }

        #error {
          max-width: 760px;
          white-space: pre-wrap;
          color: #86198f;
          font: 13px/1.45 ui-monospace, "SF Mono", Menlo, Consolas, monospace;
        }

        @media (prefers-color-scheme: dark) {
          #error {
            color: #e879f9;
          }
        }
      </style>
    </head>
    <body>
      <div id="surface">
        <div id="content">
          <div id="diagram"></div>
        </div>
      </div>
      <script src="mermaid.min.js"></script>
      <script>
        const initialDefinition = \(definitionJSON);
        const surface = document.getElementById('surface');
        const content = document.getElementById('content');
        const diagram = document.getElementById('diagram');
        const minScale = 0.05;
        const maxScale = 8;

        let scale = 1;
        let x = 0;
        let y = 0;
        let dragging = false;
        let lastPointer = null;
        let gestureStartScale = 1;
        let basePadding = 0;
        let baseBorder = 0;
        let lastPublishedZoomPercent = null;
        let acceptedDefinition = null;
        let renderGeneration = 0;

        let viewState = {
          baseSVGSize: null,
          baseDiagramSize: null
        };

        function clamp(value, min, max) {
          return Math.max(min, Math.min(max, value));
        }

        function publishZoom() {
          const percent = Math.round(scale * 100);
          if (percent === lastPublishedZoomPercent) {
            return;
          }
          lastPublishedZoomPercent = percent;
          window.webkit?.messageHandlers?.mermy?.postMessage({ type: 'zoom', percent });
        }

        function issueLineFromError(error) {
          const message = String(error && error.message ? error.message : error);
          const match = message.match(/\\bline\\s+(\\d+)\\b/i) || message.match(/\\bline:\\s*(\\d+)\\b/i);
          if (match) {
            return Number.parseInt(match[1], 10);
          }

          const loc = error?.hash?.loc;
          if (loc && Number.isFinite(loc.first_line)) {
            return Math.max(1, loc.first_line);
          }

          return null;
        }

        function publishRenderStatus(valid, message = '', line = null) {
          window.webkit?.messageHandlers?.mermy?.postMessage({ type: 'render', valid, message, line });
        }

        function applyTransform() {
          content.style.transform = `translate(${x}px, ${y}px)`;
          publishZoom();
        }

        function readSVGSize(svg) {
          const viewBox = svg.viewBox && svg.viewBox.baseVal;
          if (viewBox && viewBox.width > 0 && viewBox.height > 0) {
            return { width: viewBox.width, height: viewBox.height };
          }

          const width = parseFloat(svg.getAttribute('width'));
          const height = parseFloat(svg.getAttribute('height'));
          if (Number.isFinite(width) && Number.isFinite(height) && width > 0 && height > 0) {
            return { width, height };
          }

          const bounds = svg.getBBox();
          return {
            width: Math.max(1, bounds.width),
            height: Math.max(1, bounds.height)
          };
        }

        function redrawForScale() {
          const svg = diagram.querySelector('svg');
          if (!svg) {
            return;
          }

          if (!viewState.baseSVGSize) {
            viewState.baseSVGSize = readSVGSize(svg);
          }

          const width = Math.max(1, viewState.baseSVGSize.width * scale);
          const height = Math.max(1, viewState.baseSVGSize.height * scale);
          svg.setAttribute('width', `${width}`);
          svg.setAttribute('height', `${height}`);
          svg.style.width = `${width}px`;
          svg.style.height = `${height}px`;
          svg.style.maxWidth = 'none';
        }

        function rememberBaseDiagramSize() {
          if (viewState.baseSVGSize) {
            viewState.baseDiagramSize = {
              width: viewState.baseSVGSize.width + basePadding * 2 + baseBorder,
              height: viewState.baseSVGSize.height + basePadding * 2 + baseBorder
            };
            return;
          }

          const bounds = diagram.getBoundingClientRect();
          if (bounds.width > 0 && bounds.height > 0) {
            viewState.baseDiagramSize = {
              width: bounds.width / scale,
              height: bounds.height / scale
            };
          }
        }

        function zoomAt(nextScale, clientX, clientY) {
          const rect = surface.getBoundingClientRect();
          const next = clamp(nextScale, minScale, maxScale);
          const px = clientX - rect.left;
          const py = clientY - rect.top;
          const wx = (px - x) / scale;
          const wy = (py - y) / scale;
          scale = next;
          x = px - wx * scale;
          y = py - wy * scale;
          redrawForScale();
          applyTransform();
        }

        function zoomBy(multiplier) {
          const rect = surface.getBoundingClientRect();
          zoomAt(scale * multiplier, rect.left + rect.width / 2, rect.top + rect.height / 2);
        }

        function fitToView() {
          const rect = surface.getBoundingClientRect();
          rememberBaseDiagramSize();
          if (!viewState.baseDiagramSize) {
            return;
          }

          const padding = 96;
          const next = clamp(
            Math.min(
              (rect.width - padding) / viewState.baseDiagramSize.width,
              (rect.height - padding) / viewState.baseDiagramSize.height
            ),
            minScale,
            2
          );
          scale = next;
          x = (rect.width - viewState.baseDiagramSize.width * scale) / 2;
          y = (rect.height - viewState.baseDiagramSize.height * scale) / 2;
          redrawForScale();
          applyTransform();
        }

        surface.addEventListener('wheel', (event) => {
          event.preventDefault();
          if (event.ctrlKey || Math.abs(event.deltaZ) > 0) {
            zoomAt(scale * Math.exp(-event.deltaY * 0.01), event.clientX, event.clientY);
          } else {
            x -= event.deltaX;
            y -= event.deltaY;
            applyTransform();
          }
        }, { passive: false });

        surface.addEventListener('gesturestart', (event) => {
          event.preventDefault();
          gestureStartScale = scale;
        }, { passive: false });

        surface.addEventListener('gesturechange', (event) => {
          event.preventDefault();
          zoomAt(gestureStartScale * event.scale, event.clientX, event.clientY);
        }, { passive: false });

        surface.addEventListener('pointerdown', (event) => {
          if (event.button !== 0) {
            return;
          }
          dragging = true;
          lastPointer = { x: event.clientX, y: event.clientY };
          surface.setPointerCapture(event.pointerId);
        });

        surface.addEventListener('pointermove', (event) => {
          if (!dragging || !lastPointer) {
            return;
          }
          x += event.clientX - lastPointer.x;
          y += event.clientY - lastPointer.y;
          lastPointer = { x: event.clientX, y: event.clientY };
          applyTransform();
        });

        surface.addEventListener('pointerup', (event) => {
          dragging = false;
          lastPointer = null;
          surface.releasePointerCapture(event.pointerId);
        });

        surface.addEventListener('pointercancel', () => {
          dragging = false;
          lastPointer = null;
        });

        window.addEventListener('resize', fitToView);

        window.mermyViewer = {
          fit: fitToView,
          actualSize() {
            const rect = surface.getBoundingClientRect();
            zoomAt(1, rect.left + rect.width / 2, rect.top + rect.height / 2);
          },
          zoomIn() {
            zoomBy(1.2);
          },
          zoomOut() {
            zoomBy(1 / 1.2);
          },
          updateDefinition(nextDefinition) {
            renderCandidate(nextDefinition, { fitAfterRender: true });
          }
        };

        const isDark = matchMedia('(prefers-color-scheme: dark)').matches;
        mermaid.initialize({
          startOnLoad: false,
          securityLevel: 'loose',
          theme: 'base',
          themeVariables: isDark ? {
            darkMode: true,
            background: '#16101f',
            mainBkg: '#2d2640',
            secondBkg: '#221a30',
            tertiaryColor: '#3d3258',
            primaryColor: '#4c1d95',
            primaryTextColor: '#f0e8ff',
            primaryBorderColor: '#a78bfa',
            lineColor: '#c4b5fd',
            secondaryColor: '#5b21b6',
            tertiaryTextColor: '#ddd6fe',
            nodeBorder: '#a78bfa',
            clusterBkg: '#2d2640',
            titleColor: '#e9d5ff',
            edgeLabelBackground: '#2d2640',
            actorBkg: '#3d3258',
            actorBorder: '#a78bfa',
            actorTextColor: '#f0e8ff',
            signalColor: '#c4b5fd',
            labelBoxBkgColor: '#4c1d95',
            labelBoxBorderColor: '#a78bfa',
            labelTextColor: '#f0e8ff',
            loopTextColor: '#e9d5ff',
            activationBorderColor: '#a78bfa',
            activationBkgColor: '#5b21b6',
            sequenceNumberColor: '#1e1533'
          } : {
            darkMode: false,
            background: '#f4f2fa',
            mainBkg: '#ede9fe',
            secondBkg: '#f5f3ff',
            tertiaryColor: '#ddd6fe',
            primaryColor: '#ede9fe',
            primaryTextColor: '#1e1533',
            primaryBorderColor: '#7c3aed',
            lineColor: '#6d28d9',
            secondaryColor: '#ddd6fe',
            tertiaryTextColor: '#5b4d78',
            nodeBorder: '#7c3aed',
            clusterBkg: '#f5f3ff',
            titleColor: '#4c1d95',
            edgeLabelBackground: '#f5f3ff',
            actorBkg: '#ede9fe',
            actorBorder: '#7c3aed',
            actorTextColor: '#1e1533',
            signalColor: '#6d28d9',
            labelBoxBkgColor: '#ede9fe',
            labelBoxBorderColor: '#7c3aed',
            labelTextColor: '#1e1533',
            loopTextColor: '#4c1d95',
            activationBorderColor: '#7c3aed',
            activationBkgColor: '#ddd6fe',
            sequenceNumberColor: '#f5f3ff'
          }
        });

        function resetDiagramMetrics() {
          viewState.baseSVGSize = null;
          viewState.baseDiagramSize = null;
        }

        function showError(error) {
          diagram.innerHTML = `<div id="error">${String(error && error.message ? error.message : error)}</div>`;
          resetDiagramMetrics();
          scale = 1;
          redrawForScale();
          rememberBaseDiagramSize();
          requestAnimationFrame(fitToView);
        }

        async function renderCandidate(nextDefinition, options = {}) {
          const generation = ++renderGeneration;
          const trimmedDefinition = nextDefinition.trim();

          if (!trimmedDefinition) {
            publishRenderStatus(false, 'Diagram is empty.');
            return;
          }

          try {
            const result = await mermaid.render(`mermy-${Date.now()}-${generation}`, nextDefinition);
            if (generation !== renderGeneration) {
              return;
            }

            acceptedDefinition = nextDefinition;
            diagram.innerHTML = result.svg;
            resetDiagramMetrics();
            redrawForScale();
            rememberBaseDiagramSize();
            if (result.bindFunctions) {
              result.bindFunctions(diagram);
            }
            publishRenderStatus(true);

            if (options.fitAfterRender) {
              requestAnimationFrame(fitToView);
            } else {
              requestAnimationFrame(() => {
                redrawForScale();
                applyTransform();
              });
            }
          } catch (error) {
            if (generation !== renderGeneration) {
              return;
            }

            publishRenderStatus(false, String(error && error.message ? error.message : error), issueLineFromError(error));
            if (!acceptedDefinition) {
              showError(error);
            }
          }
        }

        renderCandidate(initialDefinition, { fitAfterRender: true });
      </script>
    </body>
    </html>
    """
}

func jsonString(_ value: String) -> String {
    let data = try! JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
    return String(data: data, encoding: .utf8)!
}
