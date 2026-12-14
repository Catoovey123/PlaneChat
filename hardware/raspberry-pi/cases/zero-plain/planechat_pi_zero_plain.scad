
// PlaneChat Pi Zero 2 W plain (non-MagSafe) case — parametric, mm.
// Merged single design: micro-USB PWR (mains/charging) + battery/UPS bay.
// part = "shell" | "lid" | "all" | "exploded"
part = "all";
board_w = 30; board_l = 65; board_t = 1.6;   // Pi Zero 2 W (Zero/Zero W same outline)
hole_spacing_x = 23; hole_spacing_y = 58;     // Pi Zero mounting holes, M2.5
board_y = 2;                                  // board centre; antenna end +Y
cavity_depth = 20;                            // bay + raised board + header clearance
outer_w = 40; outer_l = 84; corner_r = 6; wall = 2.2; floor_t = 2.0; lid_t = 2.2;
port_cutout_h = 7;                            // port band slots, +X edge (raised board)
hdmi_y = board_y+16; usb_otg_y = board_y-4; usb_pwr_y = board_y-20; // approx: measure your board/plugs!
sd_slot_w = 16; vent_slots = 3;
antenna_bump = true; antenna_keepout_l = 12;  // +Y end: no metal/wiring
feet = true; lanyard = true; $fn = 64;
board_shelf_h = 9;                            // board raised on bosses; bay below
battery_bay = true;                           // merged USB + battery: ONE design
cell_max_w = 28; cell_max_l = 33; cell_max_t = 7;   // pouch cell under board
charger_bay_l = 15;                           // -Y pocket: charge+boost/UPS board
switch_slot_w = 9; switch_x = 10;             // slide-switch slot, -Y end wall
module rrect(w,l,r,h) hull() for(x=[-w/2+r,w/2-r],y=[-l/2+r,l/2-r])
  translate([x,y,0]) cylinder(r=r,h=h);
module shell() difference() {
  rrect(outer_w,outer_l,corner_r,floor_t+cavity_depth);
  translate([0,0,floor_t]) rrect(outer_w-2*wall,outer_l-2*wall,corner_r-wall,cavity_depth+1);
  for(y=[hdmi_y,usb_otg_y,usb_pwr_y])  // mini-HDMI + 2x micro-USB, +X edge
    translate([outer_w/2-wall-1,y-7,floor_t+8]) cube([wall+2,14,port_cutout_h]);
  translate([-6-sd_slot_w/2,-outer_l/2-1,floor_t+8]) cube([sd_slot_w,wall+2,port_cutout_h]); // microSD
  translate([switch_x-switch_slot_w/2,-outer_l/2-1,floor_t+1])  // slide-switch slot
    cube([switch_slot_w,wall+2,6]);
  translate([-outer_w/2-1,board_y+24,floor_t+board_shelf_h+2]) rotate([0,90,0]) cylinder(d=3,h=wall+2); // LED
}
module bosses() for(x=[-hole_spacing_x/2,hole_spacing_x/2])
  for(y=[board_y-hole_spacing_y/2,board_y+hole_spacing_y/2])
    translate([x,y,floor_t]) difference() {   // tall bosses = board shelf over bay
      cylinder(d=6.4,h=board_shelf_h); translate([0,0,-0.1]) cylinder(d=2.8,h=board_shelf_h+0.2); }
module battery_bay_walls() if (battery_bay) {
  for(x=[-17,15]) translate([x,board_y-34,floor_t]) cube([2,56,board_shelf_h+2.2]);
  translate([-15,board_y-34,floor_t]) cube([30,2,7]);          // charger end stop
  translate([-15,board_y+20,floor_t]) cube([30,2,board_shelf_h]); // antenna edge stop
  for(x=[-15,5]) translate([x,board_y-17,floor_t]) cube([10,2,5]); // divider stubs
  for(x=[4,14]) translate([x,-outer_l/2+wall,floor_t])        // switch pocket rails
    cube([2,(board_y-34)-(-outer_l/2+wall),6]);
}
module feet_pads() if (feet) for(x=[-14,14]) for(y=[-34,34])
  translate([x,y,-1.2]) cylinder(d=8,h=1.2);  // stick-on rubber feet seats
module lid() difference() {
  union() {
    rrect(outer_w,outer_l,corner_r,lid_t);
    translate([0,0,-2.6]) difference() {  // snap lip
      rrect(outer_w-2*wall-0.6,outer_l-2*wall-0.6,corner_r-wall,2.6);
      translate([0,0,-0.1]) rrect(outer_w-2*wall-4.6,outer_l-2*wall-4.6,corner_r-wall-2,2.8); }
    if (antenna_bump) translate([0,outer_l/2-12,lid_t]) rotate([0,90,0])
      cylinder(d=10,h=30,center=true);
  }
  for(i=[0:vent_slots-1]) translate([-12+i*12,-26,-1]) hull() {  // vent slots
    cylinder(d=4,h=lid_t+2); translate([0,44,0]) cylinder(d=4,h=lid_t+2); }
  translate([0,outer_l/2-12,lid_t+1]) rotate([0,90,0]) cylinder(d=6.8,h=31,center=true);
}
module lanyard_loop() if (lanyard)
  translate([outer_w/2+3,-outer_l/2+12,5]) rotate([90,0,0])
    difference(){ cylinder(d=14,h=4,center=true); cylinder(d=8,h=5,center=true); }
if (part=="shell"||part=="all"||part=="exploded") { shell(); bosses(); battery_bay_walls(); feet_pads(); lanyard_loop(); }
if (part=="lid") lid();
if (part=="all") translate([0,0,floor_t+cavity_depth]) lid();
if (part=="exploded") translate([0,0,floor_t+cavity_depth+18]) lid();
