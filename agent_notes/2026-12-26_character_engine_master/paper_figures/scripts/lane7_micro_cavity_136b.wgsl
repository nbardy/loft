// Cook 01 | local diffuse boundary operator. Store in a storage buffer as
// array<array<u32, 34>> (136 B stride). Low half first, little endian.
// [0,28) Q(i,j), i<j lexicographic; [28,60) Z(i,port); [60,68) A(i).
// Precondition: baker validated connected-to-port graph and nonnegative
// self exchange, finite 0 < rho <= 1 (tested 0.02..1). One wavelength.
// Returns raw symmetric S, row major. For transfer fractions divide row a
// by incoming area w[a]. No direct port flight or specular transport.
fn micro_cavity_136b(p: array<u32, 34>, rho: array<f32, 8>) -> array<f32, 16> {
    var l: array<array<f32, 8>, 8>;
    var u: array<array<f32, 4>, 8>;
    var s: array<f32, 16>;

    // Diagonal = off-diagonal degree + escape + absorption.
    // Avoid subtracting the rounded self exchange from a much larger area.
    for (var i = 0u; i < 8u; i++) {
        let a = unpack2x16float(p[30u + i / 2u])[i % 2u];
        l[i][i] = a * ((1.0 - rho[i]) / rho[i]);
        for (var k = 0u; k < 2u; k++) {
            let z = unpack2x16float(p[14u + 2u * i + k]);
            u[i][2u * k] = z.x;
            u[i][2u * k + 1u] = z.y;
            l[i][i] += z.x + z.y;
        }
    }
    var edge = 0u;
    for (var i = 0u; i < 8u; i++) {
        for (var j = i + 1u; j < 8u; j++) {
            let q = unpack2x16float(p[edge / 2u])[edge % 2u];
            l[j][i] = -q;
            l[i][i] += q;
            l[j][j] += q;
            edge++;
        }
    }

    // H = L L^T. Solve L U = Z, then S = U^T U. No backward solve.
    for (var i = 0u; i < 8u; i++) {
        for (var j = 0u; j < i; j++) {
            var v = l[i][j];
            for (var k = 0u; k < j; k++) {
                v -= l[i][k] * l[j][k];
            }
            l[i][j] = v / l[j][j];
        }
        var d = l[i][i];
        for (var k = 0u; k < i; k++) {
            d -= l[i][k] * l[i][k];
        }
        l[i][i] = sqrt(d);
        for (var a = 0u; a < 4u; a++) {
            var v = u[i][a];
            for (var k = 0u; k < i; k++) {
                v -= l[i][k] * u[k][a];
            }
            u[i][a] = v / l[i][i];
        }
    }
    for (var a = 0u; a < 4u; a++) {
        for (var b = a; b < 4u; b++) {
            var v = 0.0;
            for (var i = 0u; i < 8u; i++) {
                v += u[i][a] * u[i][b];
            }
            s[4u * a + b] = v;
            s[4u * b + a] = v;
        }
    }
    return s;
}
