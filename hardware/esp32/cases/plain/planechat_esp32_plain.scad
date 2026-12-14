
// PlaneChat ESP32 plain relay case (no magnetic ring) — parametric, mm.
// Single merged design: USB-C power/charging + LiPo battery bay +
// charger bay + switch slot.  part = "shell" | "lid" | "all" | "exploded"
part = "all";
board_w = 28; board_l = 55; board_t = 1.6;      // typical ESP32 DevKit; boards differ!
board_clear = 1.2;
cavity_depth = 18;  // LiPo under raised board shelf + charger bay
outer_w = 44; outer_l = 72; corner_r = 7; wall = 2.4; floor_t = 2.0; lid_t = 2.2;
usb_w = 14; usb_h = 6;                          // USB-C or micro-USB, bottom edge
vent_slots = 4; antenna_bump = true; antenna_channel_w = 10;
antenna_keepout_l = 10;                         // +Y end: no metal/battery under PCB antenna
battery_w = 34; battery_l = 52; battery_t = 8;  // max LiPo cell, measure yours
charger_bay_w = 30; charger_bay_l = 10;         // TP4056 / IP5306 bay at USB end
switch_slot_l = 12; lanyard = true; $fn = 64;
module rrect(w,l,r,h) hull() for(x=[-w/2+r,w/2-r],y=[-l/2+r,l/2-r])
  translate([x,y,0]) cylinder(r=r,h=h);
module shell() difference() {
  rrect(outer_w,outer_l,corner_r,floor_t+cavity_depth);
  translate([0,0,floor_t]) rrect(outer_w-2*wall,outer_l-2*wall,corner_r-wall,cavity_depth+1);
  translate([-usb_w/2,-outer_l/2-1,floor_t]) cube([usb_w,wall+2,usb_h]); // USB cutout
  // slide-switch slot, right wall
  translate([outer_w/2-wall-1,-14-switch_slot_l/2,floor_t+2]) cube([wall+2,switch_slot_l,5]);
  // LED window + boot/reset pinholes, right wall
  translate([outer_w/2-wall-1,-24,floor_t+4]) rotate([0,90,0]) cylinder(d=3,h=wall+2);
  translate([outer_w/2-wall-1,-29,floor_t+4]) rotate([0,90,0]) cylinder(d=1.8,h=wall+2);
}
module rails() {  // board slide rails + antenna keep-out stops at +Y
  rail_z = floor_t+9;  // raised shelf over the battery bay
  for(x=[-board_w/2-1,board_w/2-1]) {
    translate([x,-30,rail_z]) cube([2,56,2.2]);
    translate([x,-30,floor_t]) cube([2,56,9]); // shelf legs
  }
  for(x=[-board_w/2,board_w/2-3]) translate([x,24,rail_z]) cube([3,3,4]);
}
module battery_bay() {  // battery + charger bays, always fitted
  translate([-battery_w/2,-22,floor_t]) cube([battery_w,battery_l,1]);       // bay pad
  translate([-battery_w/2,-22,floor_t+1]) cube([2,battery_l,5]);
  translate([battery_w/2-2,-22,floor_t+1]) cube([2,battery_l,5]);
  translate([-battery_w/2,28,floor_t+1]) cube([battery_w,2,5]);             // end stop
  translate([-charger_bay_w/2,-34,floor_t]) cube([charger_bay_w,charger_bay_l,2]);
  translate([-2,-24,floor_t]) cube([4,4,1.2]);                              // wiring channel
}
module lid() difference() {
  union() {
    rrect(outer_w,outer_l,corner_r,lid_t);
    translate([0,0,-2.6]) difference() {  // snap lip
      rrect(outer_w-2*wall-0.6,outer_l-2*wall-0.6,corner_r-wall,2.6);
      translate([0,0,-0.1]) rrect(outer_w-2*wall-4.6,outer_l-2*wall-4.6,corner_r-wall-2,2.8); }
    if (antenna_bump) translate([0,outer_l/2-12,lid_t]) rotate([0,90,0])
      cylinder(d=antenna_channel_w,h=34,center=true);
  }
  for(i=[0:vent_slots-1]) translate([-15+i*10,-24,-1]) hull() {  // vent slots
    cylinder(d=4,h=lid_t+2); translate([0,40,0]) cylinder(d=4,h=lid_t+2); }
  translate([0,outer_l/2-12,lid_t+1]) rotate([0,90,0])
    cylinder(d=antenna_channel_w-3.2,h=35,center=true);          // antenna channel
}
module lanyard_loop() if (lanyard)
  translate([outer_w/2+3,-outer_l/2+12,5]) rotate([90,0,0])
    difference(){ cylinder(d=14,h=4,center=true); cylinder(d=8,h=5,center=true); }
if (part=="shell"||part=="all"||part=="exploded") { shell(); rails(); battery_bay(); lanyard_loop(); }
if (part=="lid") lid();
if (part=="all") translate([0,0,floor_t+cavity_depth]) lid();
if (part=="exploded") translate([0,0,floor_t+cavity_depth+18]) lid();
