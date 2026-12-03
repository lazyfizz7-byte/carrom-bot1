import 'dart:math' as math;
import 'package:flutter/material.dart';

void main() => runApp(const MaterialApp(
  home: CarromAimDemo(),
  debugShowCheckedModeBanner: false,
));

// ---------- MATH HELPERS ----------
double dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
Offset norm(Offset a) => a.distance == 0 ? Offset.zero : a / a.distance;

class CoinObj {
  final Offset pos;
  final Color color;
  const CoinObj(this.pos, this.color);
}

class Prediction {
  final List<Offset> strikerPath;
  final List<Offset> coinPath;
  final CoinObj? hitCoin;
  final bool willPot;
  Prediction(this.strikerPath, this.coinPath, this.hitCoin, this.willPot);
}

// ---------- AIM ENGINE ----------
class AimEngine {
  static const double boardSize = 800;
  static const double coinR = 16;
  static const double strikerR = 20;
  static const List<Offset> pockets = [
    Offset(40, 40), Offset(760, 40),
    Offset(40, 760), Offset(760, 760),
  ];

  // Wall bounce path
  static List<Offset> bouncePath(Offset origin, Offset dir, double r, int bounces) {
    var points = <Offset>[origin];
    var o = origin;
    var d = norm(dir);
    for (int i = 0; i <= bounces; i++) {
      double tx = double.infinity, ty = double.infinity;
      if (d.dx > 0.0001) tx = ((800 - r) - o.dx) / d.dx;
      if (d.dx < -0.0001) tx = (r - o.dx) / d.dx;
      if (d.dy > 0.0001) ty = ((800 - r) - o.dy) / d.dy;
      if (d.dy < -0.0001) ty = (r - o.dy) / d.dy;

      double t = math.min(tx, ty);
      if (t.isInfinite) break;
      Offset end = o + d * t;
      points.add(end);
      if (i == bounces) break;
      d = tx < ty ? Offset(-d.dx, d.dy) : Offset(d.dx, -d.dy);
      o = end + d * 0.5;
    }
    return points;
  }

  // Main Raycast: Striker -> Coin -> Pocket / Wall
  static Prediction predict(Offset striker, Offset aimDir, List<CoinObj> coins) {
    Offset dir = norm(aimDir);
    CoinObj? hitCoin;
    double bestT = double.infinity;
    Offset? ghost;

    double R = coinR + strikerR;
    for (var coin in coins) {
      Offset toCoin = coin.pos - striker;
      double tca = dot(toCoin, dir);
      if (tca < 0) continue;
      double d2 = dot(toCoin, toCoin) - tca * tca;
      if (d2 > R * R) continue;
      double t = tca - math.sqrt(R * R - d2);
      if (t < bestT) {
        bestT = t;
        hitCoin = coin;
        ghost = striker + dir * t;
      }
    }

    if (hitCoin == null) {
      return Prediction(bouncePath(striker, dir, strikerR, 3), [], null, false);
    }

    // Ghost Ball -> Coin Direction
    Offset coinDir = norm(hitCoin.pos - ghost!);

    // Will coin go to pocket?
    bool willPot = false;
    Offset? potPocket;
    for (var p in pockets) {
      double tca = dot(p - hitCoin.pos, coinDir);
      if (tca < 0) continue;
      Offset closest = hitCoin.pos + coinDir * tca;
      if ((closest - p).distance < 38) { willPot = true; potPocket = p; break; }
    }

    List<Offset> coinPath = willPot
        ? [hitCoin.pos, potPocket!]
        : bouncePath(hitCoin.pos, coinDir, coinR, 2);

    // Striker deflection after hit
    Offset deflect = dir - coinDir * dot(dir, coinDir);
    List<Offset> strikerPath;
    if (deflect.distance > 0.2) {
      strikerPath = [striker, ...bouncePath(ghost, norm(deflect), strikerR, 1)];
    } else {
      strikerPath = [striker, ghost];
    }

    return Prediction(strikerPath, coinPath, hitCoin, willPot);
  }

  // AI: Find best coin + pocket automatically
  static double? bestAimAngle(Offset striker, List<CoinObj> coins) {
    double bestScore = double.infinity;
    double? bestAngle;
    double R = coinR + strikerR;

    for (var coin in coins) {
      for (var pocket in pockets) {
        Offset pocketDir = norm(pocket - coin.pos);
        Offset ghostReq = coin.pos - pocketDir * R;
        if (ghostReq.dx < 0 || ghostReq.dx > 800 || ghostReq.dy < 0 || ghostReq.dy > 800) continue;
        Offset aimDir = norm(ghostReq - striker);

        double cut = math.acos(dot(aimDir, pocketDir).clamp(-1.0, 1.0).toDouble());
        if (cut > 1.35) continue; // cut too hard, impossible

        // Blocker check
        bool blocked = false;
        Offset segDir = norm(ghostReq - striker);
        double segLen = (ghostReq - striker).distance;
        for (var other in coins) {
          if (other == coin) continue;
          double t = dot(other.pos - striker, segDir);
          if (t > 0 && t < segLen) {
            Offset closest = striker + segDir * t;
            if ((closest - other.pos).distance < coinR * 2) blocked = true;
          }
        }
        if (blocked) continue;

        double score = cut * 1000 + (ghostReq - striker).distance + (pocket - coin.pos).distance * 0.5;
        if (score < bestScore) {
          bestScore = score;
          bestAngle = math.atan2(aimDir.dy, aimDir.dx);
        }
      }
    }
    return bestAngle;
  }
}

// ---------- PAINTER ----------
class BoardPainter extends CustomPainter {
  final Offset striker;
  final List<CoinObj> coins;
  final Prediction pred;
  BoardPainter(this.striker, this.coins, this.pred);

  void drawPath(Canvas c, List<Offset> pts, Color col, double w) {
    var p = Paint()..color = col..strokeWidth = w..strokeCap = StrokeCap.round;
    for (int i = 0; i < pts.length - 1; i++) c.drawLine(pts[i], pts[i + 1], p);
  }

  @override
  void paint(Canvas canvas, Size size) {
    double s = size.width / 800;
    canvas.scale(s, s);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 800, 800), Paint()..color = const Color(0xFFF0C48C));
    canvas.drawRect(const Rect.fromLTWH(50, 50, 700, 700),
        Paint()..color = Colors.transparent..style = PaintingStyle.stroke..strokeWidth = 4..color = Colors.brown);

    for (var p in AimEngine.pockets) {
      canvas.drawCircle(p, 36, Paint()..color = Colors.black);
    }

    drawPath(canvas, pred.strikerPath, Colors.white, 4);
    if (pred.coinPath.isNotEmpty) {
      drawPath(canvas, pred.coinPath, pred.willPot ? Colors.green : Colors.yellow, 4);
    }

    for (var coin in coins) {
      canvas.drawCircle(coin.pos, AimEngine.coinR, Paint()..color = coin.color);
      canvas.drawCircle(coin.pos, AimEngine.coinR,
          Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.black);
    }
    canvas.drawCircle(striker, AimEngine.strikerR, Paint()..color = Colors.white);
    canvas.drawCircle(striker, AimEngine.strikerR,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.black);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// ---------- DEMO UI ----------
class CarromAimDemo extends StatefulWidget {
  const CarromAimDemo({super.key});
  @override
  State<CarromAimDemo> createState() => _CarromAimDemoState();
}

class _CarromAimDemoState extends State<CarromAimDemo> {
  Offset striker = const Offset(400, 650);
  double aimAngle = -math.pi / 2;
  List<CoinObj> coins = const [
    CoinObj(Offset(400, 400), Colors.white),
    CoinObj(Offset(400, 350), Colors.red),
    CoinObj(Offset(500, 300), Colors.black),
    CoinObj(Offset(320, 280), Colors.white),
  ];

  @override
  Widget build(BuildContext context) {
    var dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
    var pred = AimEngine.predict(striker, dir, coins);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text("Carrom Aim Engine")),
      body: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: LayoutBuilder(builder: (context, constraints) {
              return GestureDetector(
                onPanDown: (d) => _update(d.localPosition, constraints.maxWidth),
                onPanUpdate: (d) => _update(d.localPosition, constraints.maxWidth),
                child: CustomPaint(painter: BoardPainter(striker, coins, pred), child: const SizedBox.expand()),
              );
            }),
          ),
          const SizedBox(height: 20),
          Text(
            pred.willPot ? "POT SHOT!" : pred.hitCoin != null ? "Coin Hit" : "Wall Shot",
            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
            onPressed: () {
              var angle = AimEngine.bestAimAngle(striker, coins);
              if (angle != null) setState(() => aimAngle = angle);
            },
            child: const Text("FIND BEST SHOT (AI)"),
          )
        ],
      ),
    );
  }

  void _update(Offset local, double size) {
    Offset boardPos = local / size * 800;
    if ((boardPos - striker).distance > 20) {
      setState(() => aimAngle = math.atan2(boardPos.dy - striker.dy, boardPos.dx - striker.dx));
    }
  }
}
