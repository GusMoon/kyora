// Las reglas de admin-users: lo puro, sin Deno ni red. Se ejecuta con Node 22.18 o posterior:
//   node --test server/supabase/functions/admin-users/rules.test.ts
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { describe, it } from "node:test";
import { emailFor, hashCode, newCode, normalizeEmail, normalizeUsername, parseRole, validPassword } from "./rules.ts";

describe("nombre de usuario", () => {
  it("acepta minúsculas, números, punto, guion y guion bajo, y pasa a minúsculas", () => {
    assert.equal(normalizeUsername("  Maria_01 "), "maria_01");
    assert.equal(normalizeUsername("a.b-c"), "a.b-c");
  });
  it("rechaza lo corto, lo largo, los espacios, los acentos y los puntos seguidos", () => {
    for (const bad of ["ab", "a".repeat(25), "mi nombre", "maría", ".ana", "ana.", "an..a", "", null, undefined]) {
      assert.equal(normalizeUsername(bad), null, String(bad));
    }
  });
  it("el correo inventado se arma con el dominio local", () => {
    assert.equal(emailFor("ana"), "ana@kyra.local");
  });
});

describe("contraseña y rol", () => {
  it("pide al menos 6 caracteres", () => {
    assert.equal(validPassword("12345"), false);
    assert.equal(validPassword("123456"), true);
    assert.equal(validPassword(undefined), false);
  });
  it("solo admin o intern", () => {
    assert.equal(parseRole("admin"), "admin");
    assert.equal(parseRole("intern"), "intern");
    assert.equal(parseRole("root"), null);
  });
});

describe("código de 6 dígitos", () => {
  it("siempre tiene 6 dígitos, con ceros a la izquierda", () => {
    assert.equal(newCode(() => 42), "000042");
    assert.equal(newCode(() => 999_999), "999999");
    for (let i = 0; i < 200; i++) assert.match(newCode(), /^\d{6}$/);
  });
  it("el hash es sha256(código + id): lo mismo que calcula claim_account en SQL", async () => {
    const id = "3f2c1b9e-0000-4000-8000-000000000001";
    const expected = createHash("sha256").update("123456" + id, "utf8").digest("hex");
    assert.equal(await hashCode("123456", id), expected);
    assert.notEqual(await hashCode("123457", id), expected);
  });
});

describe("correo escrito a mano", () => {
  it("se pasa a minúsculas y lo que no es un correo se rechaza", () => {
    assert.equal(normalizeEmail("  Tia.Ana@Correo.COM "), "tia.ana@correo.com");
    assert.equal(normalizeEmail("ana"), null);
    assert.equal(normalizeEmail("ana@correo"), null);
    assert.equal(normalizeEmail("a b@correo.com"), null);
  });
});
