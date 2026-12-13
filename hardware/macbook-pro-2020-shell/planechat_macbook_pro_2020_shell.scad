// PlaneChat MacBook Pro 13-inch (2020) lid-back (top-half) shell — parametric, mm.
// Fits the lid BACK only; nothing goes inside the laptop or over the screen.
// Models: A2338 (M1), A2251 / A2289 (Intel) — all 304.1 x 212.4 x 15.6 mm
// closed (Apple tech specs). NOT 14"/16" Pro, NOT MacBook Air: different lid.
// MEASURE FIRST: lid width/depth, corner radius, logo position, your board
// and battery. Published footprint is for the whole closed machine; the lid
// back flat, its edge roll and corner radius are not published to 0.1 mm.
// part = "shell" | "cover" | "all" | "exploded"
// variant = "battery" (LiPo + charger) | "usb" (USB-C powered, no battery)
part = "all";
variant = "battery";

// --- laptop / plate ---
lid_w = 304.1; lid_d = 212.4;      // 13" MBP 2020 footprint (all variants)
inset = 6;                          // plate inset from each lid edge
plate_w = lid_w - 2*inset;          // 292.1
plate_d = lid_d - 2*inset;          // 200.4
corner_r = 12;                      // APPROX lid corner radius: measure yours
plate_t = 1.4;                      // thin skin: lid weight / hinge load!
logo_window = true;                 // optional circular window over Apple logo
logo_r = 27; logo_x = 0; logo_y = 0; // logo approx centred: measure yours
keepout_d = 30;                     // antenna keep-out strip along top edge:
                                    // plastic only, no board/battery/metal there
                                    // (Mac antennas live at the lid top edge;
                                    //  keep ESP32 antenna end pointing at it)

// --- raised housing (hinge-side third, below logo) ---
housing_x0 = -128; housing_x1 = 128;
housing_y0 = -90;  housing_y1 = -26;   // y0 = hinge side, y1 = toward logo
wall = 2.2;
bay_h = (variant == "battery") ? 12.5 : 9.5;
cover_t = 1.8;

// --- electronics (measure yours; variants vary a lot) ---
board_w = 28; board_l = 55;         // typical ESP32 DevKit, antenna end +Y
board_cx = -97;                     // ESP32 bay centre x; USB-C at hinge wall
battery_w = 92; battery_l = 50; battery_t = 8;  // max flat LiPo pouch
charger_w = 52; charger_l = 30;     // TP4056 / IP5306 class board
usb_w = 12; usb_h = 7;              // USB-C cutout (plug + fingers clearance)
switch_w = 12;                      // power-switch slot (battery variant)

// --- mounting: no screws into laptop, no permanent adhesive ---
use_clips = true;                   // edge clips (sides+top, never hinge).
                                    // WARNING: hooks may stop lid closing
                                    // fully / trigger sleep issues: test, or
                                    // set false and use tape pads only.
use_tape_pads = true;               // underside frames for removable pads
tape_pad_w = 30; tape_pad_d = 18;   // e.g. 3M Command / removable gel pads
$fn = 64;

module rrect(w, d, r, h) hull()
  for (x = [-w/2+r, w/2-r], y = [-d/2+r, d/2-r])
    translate([x, y, 0]) cylinder(r = r, h = h);

module plate() difference() {
  union() {
    rrect(plate_w, plate_d, corner_r, plate_t);
    // perimeter stiffening frame + ribs (outer face)
    difference() { rrect(plate_w, plate_d, corner_r, plate_t + 0.6);
      translate([0,0,-0.1]) rrect(plate_w-5, plate_d-5, corner_r-2.5, plate_t+0.8); }
    for (x = [-128,-64,64,128]) translate([x-1,-18,plate_t]) cube([2,78,1.1]);
    translate([-140,58,plate_t]) cube([280,2,1.1]);
    // antenna keep-out boundary + marking/vent ribs (plastic only)
    translate([-plate_w/2+8, plate_d/2-keepout_d, plate_t])
      cube([plate_w-16, 1.6, 0.9]);
    for (i = [0:11]) translate([-132+i*24, plate_d/2-keepout_d+6, plate_t])
      cube([12, 2, 0.8]);
  }
  if (logo_window) translate([logo_x, logo_y, -1])
    cylinder(r = logo_r, h = plate_t + 3);
}
module logo_rim() if (logo_window) translate([logo_x, logo_y, 0])
  difference() { cylinder(r = logo_r+6, h = plate_t);
                 translate([0,0,-0.1]) cylinder(r = logo_r, h = plate_t+0.2); }

module housing() difference() {
  translate([housing_x0, housing_y0, plate_t])
    cube([housing_x1-housing_x0, housing_y1-housing_y0, bay_h]);
  // hollow interior
  translate([housing_x0+wall, housing_y0+wall, plate_t])
    cube([housing_x1-housing_x0-2*wall, housing_y1-housing_y0-2*wall, bay_h+1]);
  // USB-C cutout: ESP32 (both variants), hinge-side wall
  translate([board_cx-usb_w/2, housing_y0-1, plate_t+1])
    cube([usb_w, wall+2, usb_h]);
  if (variant == "battery") {
    // charger USB-C in + power switch slot, hinge-side wall
    translate([68-usb_w/2, housing_y0-1, plate_t+1]) cube([usb_w, wall+2, usb_h]);
    translate([98-switch_w/2, housing_y0-1, plate_t+2]) cube([switch_w, wall+2, 6]);
  }
  // vent slots in logo-side wall
  for (x = [-80,-24,32,88]) translate([x, housing_y1-wall-1, plate_t+2])
    cube([24, wall+2, bay_h-4]);
}

module bays() {
  // ESP32 bay: slide rails + antenna-end stop (antenna toward keep-out)
  for (dx = [-board_w/2-2.4, board_w/2+0.4])
    translate([board_cx+dx, housing_y0+4, plate_t]) cube([2, board_l+4, 2.4]);
  translate([board_cx-board_w/2-2.4, housing_y0+6+board_l, plate_t])
    cube([board_w+4.8, 2, 4]);
  translate([-78, housing_y0+wall, plate_t])
    cube([2, housing_y1-housing_y0-2*wall, bay_h-2]);   // divider
  if (variant == "battery") {
    // battery bay: foam-pad floor, walls, retaining lip
    translate([-66,-84,plate_t]) cube([battery_w+4, battery_l+4, 0.8]);
    translate([-66,-84,plate_t+0.8]) cube([2, battery_l+4, 5]);
    translate([-66+battery_w+2,-84,plate_t+0.8]) cube([2, battery_l+4, 5]);
    translate([-66,-84+battery_l+2,plate_t+0.8]) cube([battery_w+4, 2, 5]);
    translate([-66,-86,plate_t+0.8]) cube([battery_w+4, 2, 3]);
    // charger/boost bay + wiring channels
    translate([44,-86,plate_t]) cube([charger_w, charger_l, 1]);
    translate([44,-58,plate_t+1]) cube([charger_w, 2, 3]);
    translate([38,-70,plate_t]) cube([6, 4, 1.2]);
    translate([-76,-70,plate_t]) cube([10, 4, 1.2]);
  } else {
    // USB-C powered: shallow tray, cable guide posts, strain-relief exit
    translate([-66,-84,plate_t]) cube([150, 34, 0.8]);
    for (i = [0:4]) translate([-40+i*30,-52,plate_t]) cube([3,3,6]);
    translate([84,-86,plate_t]) cube([40,26,1]);
    translate([112,-98,plate_t]) cube([3,10,3]);
    translate([124,-98,plate_t]) cube([3,10,3]);
  }
}

module clips() if (use_clips) {
  // top clips: tab to lid edge, hook down, inward lip. Trim/test closure!
  for (cx = [-95,0,95]) {
    translate([cx-11, plate_d/2-2, 0]) cube([22, inset+1.5, plate_t]);
    translate([cx-11, plate_d/2+inset-0.5, -4.5]) cube([22, 2, 4.5+plate_t]);
    translate([cx-11, plate_d/2+inset-2.5, -4.5]) cube([22, 2, 1.6]);
  }
  for (cy = [-45,35], sgn = [-1,1]) {
    translate([min(sgn*plate_w/2, sgn*(plate_w/2+inset+1.5)), cy-11, 0])
      cube([inset+1.5, 22, plate_t]);
    translate([min(sgn*(plate_w/2+inset-0.5), sgn*(plate_w/2+inset+1.5)), cy-11, -4.5])
      cube([2, 22, 4.5+plate_t]);
    translate([min(sgn*(plate_w/2+inset-2.5), sgn*(plate_w/2+inset-0.5)), cy-11, -4.5])
      cube([2, 22, 1.6]);
  }
}

module tape_pads() if (use_tape_pads)
  for (p = [[-125,72],[95,72],[-125,-8],[95,-8],[-125,-78],[95,-78]])
    translate([p[0], p[1], -0.9]) difference() {
      cube([tape_pad_w, tape_pad_d, 0.9]);
      translate([2,2,-0.1]) cube([tape_pad_w-4, tape_pad_d-4, 1.1]); }

module cover() difference() {
  union() {
    // perimeter frame + vent slats over ESP32 / battery / charger
    translate([housing_x0-1, housing_y0-1, 0]) difference() {
      cube([housing_x1-housing_x0+2, housing_y1-housing_y0+2, cover_t]);
      translate([6,6,-0.1])
        cube([housing_x1-housing_x0-10, housing_y1-housing_y0-10, cover_t+0.2]); }
    for (x = [housing_x0+5 : 14 : housing_x1-12])
      translate([x, housing_y0+5, 0]) cube([7, housing_y1-housing_y0-10, cover_t]);
    // snap lip inside housing walls
    translate([housing_x0+wall+0.4, housing_y0+wall+0.4, -3]) difference() {
      cube([housing_x1-housing_x0-2*wall-0.8, housing_y1-housing_y0-2*wall-0.8, 3]);
      translate([2,2,-0.1])
        cube([housing_x1-housing_x0-2*wall-4.8, housing_y1-housing_y0-2*wall-4.8, 3.2]); }
    for (cx = [housing_x0+9, housing_x1-9], cy = [housing_y0+9, housing_y1-9])
      translate([cx, cy, -3]) cylinder(r = 4.5, h = 3 + cover_t);  // bosses
  }
  for (cx = [housing_x0+9, housing_x1-9], cy = [housing_y0+9, housing_y1-9])
    translate([cx, cy, -3.1]) cylinder(d = 1.8, h = 3 + cover_t + 0.2); // M2 pilot
}

if (part == "shell" || part == "all" || part == "exploded") {
  plate(); logo_rim(); housing(); bays(); clips(); tape_pads();
}
if (part == "cover") cover();
if (part == "all") translate([0,0,plate_t+bay_h]) cover();
if (part == "exploded") translate([0,0,plate_t+bay_h+26]) cover();
