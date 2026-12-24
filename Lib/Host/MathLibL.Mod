MODULE MathLibL;
(* =========================================================================
   Basic Mathematical Functions

   REF: Oxford Concise Dictionary of Mathematics, Christopher Clapham

   (c) 2009-2021 CFB Software
   https://www.astrobe.com

  Permission to use, copy, modify, and/or distribute this software and its
  accompanying documentation (the "Software") for any purpose with or
  without fee is hereby granted, provided that the above copyright notice
  and this permission notice appear in all copies.

  THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHORS DISCLAIM ALL WARRANTIES
  WITH REGARD TO THE SOFTWARE, INCLUDING ALL IMPLIED WARRANTIES OF
  MERCHANTABILITY, FITNESS AND NONINFRINGEMENT.  IN NO EVENT SHALL THE
  AUTHORS BE LIABLE FOR ANY CLAIM, SPECIAL, DIRECT, INDIRECT, OR
  CONSEQUENTIAL DAMAGES OR ANY DAMAGES OR LIABILITY WHATSOEVER, WHETHER IN
  AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
  CONNECTION WITH THE DEALINGS IN OR USE OR PERFORMANCE OF THE SOFTWARE.
  ========================================================================= *)

CONST
  (* Various useful constants *)
  pi*        = 3.141592653589793;
  twoDivPi*  = 0.636619772367581;
  fourDivPi* = 1.273239544735163;
  piDivTwo*  = 1.570796326794897;
  piDivFour* = 0.785398163397448;
  ln2*       = 0.693147180559945;
  e*         = 2.718281828459045;

PROCEDURE Sqrt* ["sqrt"] (x: REAL): REAL;

PROCEDURE Ln* ["log"] (x: REAL): REAL;

PROCEDURE Exp* ["exp"] (x: REAL): REAL;

PROCEDURE Sin* ["sin"] (x: REAL): REAL;

PROCEDURE Cos* ["cos"] (x: REAL): REAL;

PROCEDURE ArcTan* ["atan"] (x: REAL): REAL;

END MathLibL.
(* vim:set ts=2 sw=2 et: *)
