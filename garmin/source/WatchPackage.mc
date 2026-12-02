// Liest das Uhr-Paket (Format AIW1, siehe FORMAT.md) aus einem ByteArray. Die Route wird beim Laden in Listen
// ausgepackt; das Wegenetz in Portionen (prepare), dabei auch in ein Raster aus 200-m-Kacheln einsortiert, damit beim
// Zeichnen nur die Wege um die eigene Position durchlaufen werden (sonst bricht die Uhr ab: „Code Executed Too Long“).

import Toybox.Lang;
import Toybox.Math;

class WatchPackage {
    // Rohdaten und Ursprung (Grad).
    public var bytes as ByteArray;
    public var originLat as Float = 0.0;
    public var originLon as Float = 0.0;
    public var nodeCount as Number = 0;
    public var edgeCount as Number = 0;
    public var nodesOffset as Number = 0;
    public var edgesOffset as Number = 0;

    // Hauptroute (die erste Strecke im Paket).
    public var routeName as String = "";
    public var routeDistance as Number = 0;
    public var pointCount as Number = 0;
    public var pointsOffset as Number = 0;
    public var maneuverCount as Number = 0;
    public var maneuversOffset as Number = 0;
    // Strecke vom Start bis zu jedem Routenpunkt (Meter).
    public var cumulative as Array<Number> = [];
    // Weitere Strecken (Varianten) im Paket.
    public var routeCount as Number = 0;

    // Route ausgepackt (Meter um den Ursprung).
    public var pointXs as Array<Number> = [];
    public var pointYs as Array<Number> = [];

    // Wegenetz ausgepackt und Raster (Kachel → Wegstücke); fertig, wenn gridReady.
    public const CELL = 200;
    public const CELLS_PER_AXIS = 400;
    public var nodeXs as Array<Number> = [];
    public var nodeYs as Array<Number> = [];
    public var gridReady as Boolean = false;
    private var _grid as Dictionary<Number, Array<Number>> = {};
    private var _preparedNodes as Number = 0;
    private var _preparedEdges as Number = 0;

    private var _metersPerDegreeLon as Float = 1.0;

    public function initialize(data as ByteArray) {
        bytes = data;
        if (data.size() < 20 || data[0] != 65 || data[1] != 73 || data[2] != 87 || data[3] != 49 || data[4] != 1) {
            throw new Lang.InvalidValueException("Kein Uhr-Paket");
        }
        routeCount = data[5];
        nodeCount = u16(6);
        edgeCount = u16(8);
        originLat = s32(12).toFloat() / 1000000.0;
        originLon = s32(16).toFloat() / 1000000.0;
        _metersPerDegreeLon = (111320.0 * Math.cos(originLat * Math.PI / 180.0)).toFloat();
        nodesOffset = 20;
        edgesOffset = nodesOffset + nodeCount * 4;
        var offset = edgesOffset + edgeCount * 4;
        // Hauptroute: Art (1), Länge (4), Namenslänge (2), Name, Punkte, Abbiegungen, Zuordnung.
        routeDistance = u32(offset + 1);
        var nameLength = u16(offset + 5);
        var nameBytes = data.slice(offset + 7, offset + 7 + nameLength);
        routeName = Toybox.StringUtil.convertEncodedString(nameBytes, {
            :fromRepresentation => Toybox.StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => Toybox.StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
        }) as String;
        offset += 7 + nameLength;
        pointCount = u16(offset);
        pointsOffset = offset + 2;
        offset = pointsOffset + pointCount * 4;
        maneuverCount = u16(offset);
        maneuversOffset = offset + 2;
        pointXs = new Array<Number>[pointCount];
        pointYs = new Array<Number>[pointCount];
        cumulative = new Array<Number>[pointCount];
        var total = 0.0;
        for (var i = 0; i < pointCount; i++) {
            var x = s16(pointsOffset + i * 4);
            var y = s16(pointsOffset + i * 4 + 2);
            pointXs[i] = x;
            pointYs[i] = y;
            if (i > 0) {
                var dx = (x - pointXs[i - 1]).toFloat();
                var dy = (y - pointYs[i - 1]).toFloat();
                total += Math.sqrt(dx * dx + dy * dy);
            }
            cumulative[i] = total.toNumber();
        }
        nodeXs = new Array<Number>[nodeCount];
        nodeYs = new Array<Number>[nodeCount];
        gridReady = edgeCount == 0;
    }

    // Wegenetz in Portionen auspacken und einsortieren (aus compute(), einmal je Sekunde), bis gridReady.
    public function prepare(budget as Number) as Void {
        if (gridReady) {
            return;
        }
        if (_preparedNodes < nodeCount) {
            var end = _preparedNodes + budget * 2;
            if (end > nodeCount) {
                end = nodeCount;
            }
            for (var n = _preparedNodes; n < end; n++) {
                nodeXs[n] = s16(nodesOffset + n * 4);
                nodeYs[n] = s16(nodesOffset + n * 4 + 2);
            }
            _preparedNodes = end;
            return;
        }
        var last = _preparedEdges + budget;
        if (last > edgeCount) {
            last = edgeCount;
        }
        for (var e = _preparedEdges; e < last; e++) {
            var a = u16(edgesOffset + e * 4);
            var b = u16(edgesOffset + e * 4 + 2);
            var keyA = cellKey(nodeXs[a], nodeYs[a]);
            var keyB = cellKey(nodeXs[b], nodeYs[b]);
            addToCell(keyA, e);
            if (keyB != keyA) {
                addToCell(keyB, e);
            }
        }
        _preparedEdges = last;
        gridReady = _preparedEdges >= edgeCount;
    }

    private function addToCell(key as Number, edge as Number) as Void {
        var list = _grid[key];
        if (list == null) {
            _grid[key] = [edge];
        } else {
            list.add(edge);
        }
    }

    // Kachel eines Punkts (Meter um den Ursprung, -32768 … 32767).
    public function cellOf(meters as Number) as Number {
        return (meters + 32768) / CELL;
    }

    public function cellKey(x as Number, y as Number) as Number {
        return cellOf(x) * CELLS_PER_AXIS + cellOf(y);
    }

    // Wegstücke einer Kachel (null: keine).
    public function cellEdges(key as Number) as Array<Number>? {
        return _grid[key];
    }

    // Zahlen (Little Endian)

    public function u16(offset as Number) as Number {
        return bytes[offset] | (bytes[offset + 1] << 8);
    }

    public function s16(offset as Number) as Number {
        var value = u16(offset);
        return value >= 32768 ? value - 65536 : value;
    }

    public function u32(offset as Number) as Number {
        return bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24);
    }

    public function s32(offset as Number) as Number {
        return u32(offset);
    }

    // Wegenetz

    public function nodeX(index as Number) as Number {
        return s16(nodesOffset + index * 4);
    }

    public function nodeY(index as Number) as Number {
        return s16(nodesOffset + index * 4 + 2);
    }

    public function edgeA(index as Number) as Number {
        return u16(edgesOffset + index * 4);
    }

    public function edgeB(index as Number) as Number {
        return u16(edgesOffset + index * 4 + 2);
    }

    // Route

    public function pointX(index as Number) as Number {
        return s16(pointsOffset + index * 4);
    }

    public function pointY(index as Number) as Number {
        return s16(pointsOffset + index * 4 + 2);
    }

    public function maneuverPoint(index as Number) as Number {
        return u16(maneuversOffset + index * 3);
    }

    public function maneuverTurn(index as Number) as Number {
        return bytes[maneuversOffset + index * 3 + 2];
    }

    // Position in Metern um den Ursprung (wie LocalProjection in coach_core).
    public function project(lat as Double or Float, lon as Double or Float) as [Float, Float] {
        var x = ((lon - originLon) * _metersPerDegreeLon).toFloat();
        var y = ((lat - originLat) * 111320.0).toFloat();
        return [x, y];
    }
}
