import { describe, expect, it } from "vitest";
import {
  isPartnerIncomeNote,
  isTaggedPartnerIncomeNote,
  partnerMarker,
  stripPartnerMarker,
} from "./purse";

describe("partner income notes", () => {
  it("keeps legacy Jackie/Chuck plain-name notes working", () => {
    expect(isPartnerIncomeNote("jackie", "Jackie")).toBe(true);
    expect(isPartnerIncomeNote("chuck", "chuck bonus")).toBe(true);
    expect(isTaggedPartnerIncomeNote("Jackie")).toBe(true);
  });

  it("matches new people only by their hidden marker", () => {
    const note = `Mom\n${partnerMarker("mom")}`;
    expect(isPartnerIncomeNote("mom", note)).toBe(true);
    expect(isPartnerIncomeNote("jackie", note)).toBe(false);
    expect(isTaggedPartnerIncomeNote(note)).toBe(true);
    expect(stripPartnerMarker(note)).toBe("Mom");
  });

  it("never treats ordinary wallet notes as partner income", () => {
    expect(isPartnerIncomeNote("mom", "Mom")).toBe(false);
    expect(isPartnerIncomeNote("family", "Family gift")).toBe(false);
    expect(isTaggedPartnerIncomeNote("Family gift")).toBe(false);
    expect(isTaggedPartnerIncomeNote("Salary")).toBe(false);
  });
});
