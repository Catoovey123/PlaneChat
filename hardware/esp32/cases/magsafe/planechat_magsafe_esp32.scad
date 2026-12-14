// ESP32 MagSafe - SIMPLE design, mirrors generate_stl.py (STL authoritative).
// Plain case + battery bay + board bay + USB power/charging hole(s) +
// minimal battery switch slot only. No vents, lanyard, antenna bump,
// LED/reset holes or extra indents. MagSafe ring pocket only.
part = "all"; // shell | lid | all | exploded
w = 76; l = 98; cavity_depth = 19.5; wall = 2.4; floor_t = 2; lid_t = 2.2; r = 8;
board_w = 27.94; board_l = 57.15; pin_row_l = 53.34; pin_spacing = 25.40; header_clear = 9.5; usb_centres = [-6.7, 6.7]; // ESP32-S3 DevKitC-1 N8R2/N16R8 44-pin dual USB-C battery_w = 30; battery_l = 62;
charger_bay_w = 18; switch_slot_l = 12;
magsafe_ring_d = 56; magsafe_ring_id = 46;
$fn = 64;
module rrect(w,l,r) hull() for(x=[-w/2+r,w/2-r]) for(y=[-l/2+r,l/2-r]) translate([x,y]) circle(r=r);
module shell() difference() {
  union() {
    linear_extrude(floor_t+cavity_depth) rrect(w,l,r);
    translate([-battery_w/2,-battery_l/2,floor_t]) cube([battery_w,2,5]); // battery bay end
    translate([-board_w/2-2,-board_l/2,floor_t]) cube([2,board_l,4]);   // board bay rail
    translate([board_w/2,-board_l/2,floor_t]) cube([2,board_l,4]);      // board bay rail
    translate([0,0,-2]) difference(){cylinder(d=63,h=2); translate([0,0,-0.1]) cylinder(d=magsafe_ring_d+0.6,h=1.6); translate([0,0,-0.1]) cylinder(d=magsafe_ring_id-0.6,h=2.2);} // plain ring pocket
  }
  translate([0,0,floor_t]) linear_extrude(cavity_depth+1) rrect(w-2*wall,l-2*wall,max(r-wall,1));
  translate([-12.2,-l/2-1,9]) cube([11,wall+2,6]); translate([1.2,-l/2-1,9]) cube([11,wall+2,6]); // dual S3 USB-C centres +-6.7 translate([20,-l/2-1,4]) cube([10,wall+2,6]); // ESP32 + charger USB-C
  translate([w/2-wall-1,-switch_slot_l/2,4]) cube([wall+2,switch_slot_l,6]); // switch slot
}
module lid() linear_extrude(lid_t) rrect(w,l,r); // plain solid lid
if(part=="shell"||part=="all"||part=="exploded") shell();
if(part=="lid") lid();
if(part=="all") translate([0,0,floor_t+cavity_depth]) lid();
if(part=="exploded") translate([0,0,floor_t+cavity_depth+18]) lid();
