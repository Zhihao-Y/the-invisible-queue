options(stringsAsFactors=FALSE)
extra_lib <- Sys.getenv("CEC4000_R_LIB",unset="")
if(nzchar(extra_lib)) .libPaths(c(extra_lib,.libPaths()))
suppressPackageStartupMessages({library(data.table);library(ggplot2);library(gridExtra);library(grid);library(ragg);library(svglite)})
out <- "outputs/phase3_revision"
P <- c(blue="#659DB5",yellow="#F2C94C",green="#83B579",gold="#D5A32D",forest="#477D63",deep="#426D88",cream="#F9E9AE",lightgreen="#C6DCA3",lightblue="#C0DCE7",text="#34443D",grey="#849087",grid="#E5E9E2",white="#FFFFFF")
theme_set(theme_classic(base_size=6.5,base_family="Helvetica")+
  theme(axis.line=element_line(linewidth=.3,colour=P["text"]),axis.ticks=element_line(linewidth=.3,colour=P["text"]),
    axis.text=element_text(colour=P["text"],size=6),axis.title=element_text(colour=P["text"],size=6.5),
    plot.title=element_text(face="bold",size=7,colour=P["text"],margin=margin(b=2)),
    plot.subtitle=element_text(size=6,colour=P["text"]),plot.tag=element_text(face="bold",size=8,colour=P["text"]),
    plot.tag.position=c(0,1),plot.margin=margin(4,4,4,4),legend.position="none"))
sc_pct <- scale_x_continuous(limits=c(0,1),breaks=c(0,.5,1),labels=c("0","50","100"),expand=expansion(mult=c(0,.02)))
save_grob <- function(g,name,w_mm,h_mm) {
  f <- file.path(out,"figures",name);w<-w_mm/25.4;h<-h_mm/25.4
  svglite::svglite(paste0(f,".svg"),width=w,height=h);grid.newpage();grid.draw(g);dev.off()
  grDevices::pdf(paste0(f,".pdf"),width=w,height=h,family="Helvetica",useDingbats=FALSE);grid.newpage();grid.draw(g);dev.off()
  ragg::agg_png(paste0(f,".png"),width=w,height=h,units="in",res=450,background="white");grid.newpage();grid.draw(g);dev.off()
}
as_grob <- function(p) ggplotGrob(p)
rules <- fread(file.path(out,"tables/rules.csv"))
conf <- fread(file.path(out,"tables/rule_conflicts.csv"))
db <- fread(file.path(out,"source_data/figure02a_deadline_bins_final.csv"))
ad <- fread(file.path(out,"source_data/figure02b_adjusted_deadline_final.csv"))
wb <- fread(file.path(out,"source_data/figure02c_waiting_bins_final.csv"))
wa <- fread(file.path(out,"source_data/figure02c_waiting_nonlinear.csv"))
dh <- fread(file.path(out,"source_data/delivery_deviation_histogram.csv"))
ds <- fread(file.path(out,"tables/delivery_deviation_summary.csv"))
ec <- fread(file.path(out,"source_data/figure02d_lateness_ecdf.csv"))

# Panel 1a. Coordinates are recentered; no absolute position is exposed.
# The start is the second merchant, not a GPS fix.
p <- fread("data/processed/two_order_episodes.csv.gz")
p[,`:=`(area=abs((recipient_A_lng-start_lng)*(recipient_B_lat-start_lat)-(recipient_B_lng-start_lng)*(recipient_A_lat-start_lat))*111.2^2*cos(start_lat*pi/180)/2,
  ax=(recipient_A_lng-start_lng)*111.2*cos(start_lat*pi/180),bx=(recipient_B_lng-start_lng)*111.2*cos(start_lat*pi/180),
  ay=(recipient_A_lat-start_lat)*111.2,by=(recipient_B_lat-start_lat)*111.2)]
p[,`:=`(xspan=pmax(0,ax,bx)-pmin(0,ax,bx),yspan=pmax(0,ay,by)-pmin(0,ay,by))]
case <- p[area>1&xspan>2&yspan>1&xspan/yspan>1.6&xspan/yspan<2.3&delta_D_km>.4&delta_D_km<.6&slack_A_min-slack_B_min>10&d_start_A_km>.3&d_start_B_km>.3&d_start_A_km<4&d_start_B_km<4&d_AB_km>.4&d_AB_km<4][order(abs(delta_D_km-.5),episode_id)][1]
stopifnot(nrow(case)==1)
actual <- if(case$Y_first_A==1) "A then B" else "B then A"
q <- data.table(point=c("S","A","B"),x=c(0,case$ax,case$bx),y=c(0,case$ay,case$by))
ang <- 0;q[,`:=`(xr=x*cos(ang)-y*sin(ang),yr=x*sin(ang)+y*cos(ang))]
seg <- rbindlist(list(data.table(route="A then B",start=c("S","A"),end=c("A","B"),leg=1:2),data.table(route="B then A",start=c("S","B"),end=c("B","A"),leg=1:2)))
seg <- merge(seg,q[,.(start=point,x=xr,y=yr)],by="start");seg<-merge(seg,q[,.(end=point,xend=xr,yend=yr)],by="end")
seg[,`:=`(xarrow=x+.88*(xend-x),yarrow=y+.88*(yend-y))]
pts <- q[rep(1:3,2)];pts[,route:=rep(c("A then B","B then A"),each=3)]
route_names <- c("A then B","B then A")
facet_names <- setNames(c(sprintf("A then B | %.2f km | %s",case$D_AB_km,if(actual=="A then B")"observed" else "alternative"),sprintf("B then A | %.2f km | %s",case$D_BA_km,if(actual=="B then A")"observed" else "alternative")),route_names)
meta <- data.table(order=c("A","B"),order_before_min=c((case$decision_time-case$order_A_time)/60,(case$decision_time-case$order_B_time)/60),eta_after_min=c(case$slack_A_min,case$slack_B_min),candidate_AB_km=case$D_AB_km,candidate_BA_km=case$D_BA_km,observed=actual)
fwrite(meta,file.path(out,"source_data","figure01a_case_timing.csv"))
fwrite(q[,.(point,xr,yr)],file.path(out,"source_data","figure01a_case_geometry_rotated.csv"))
pa <- ggplot()+geom_segment(data=seg,aes(x=x,y=y,xend=xarrow,yend=yarrow,colour=route),linewidth=.9,arrow=arrow(type="closed",length=unit(1.25,"mm")))+
  geom_point(data=pts,aes(x=xr,y=yr,fill=point),shape=21,size=2.7,stroke=.55,colour=P["text"],show.legend=FALSE)+
  geom_text(data=pts,aes(x=xr,y=yr,label=ifelse(point=="S","Start",point)),nudge_y=.2,size=2.5,fontface="bold",colour=P["text"])+
  scale_colour_manual(values=c("A then B"=unname(P["blue"]),"B then A"=unname(P["gold"])))+
  scale_fill_manual(values=c(S="white",A=unname(P["lightgreen"]),B=unname(P["yellow"])),guide="none")+
  facet_wrap(~route,nrow=1,labeller=as_labeller(facet_names))+
  coord_fixed(clip="off")+
  labs(tag="a",title="Two alternative delivery sequences",subtitle=sprintf("A: order age %.1f min, t0-ETA %.1f min;  B: order age %.1f min, t0-ETA %.1f min",meta$order_before_min[1],-meta$eta_after_min[1],meta$order_before_min[2],-meta$eta_after_min[2]))+
  theme_void(base_size=6.5,base_family="Helvetica")+
  theme(plot.title=element_text(face="bold",size=7,colour=P["text"]),plot.subtitle=element_text(size=6.2,colour=P["text"],margin=margin(b=4)),plot.tag=element_text(face="bold",size=8),plot.tag.position=c(0,1),strip.text=element_text(size=6.3,face="bold",colour=P["text"]),panel.spacing=unit(7,"mm"),plot.margin=margin(5,5,5,5),legend.position="none")

# Panel 1b. Both interval and its numerical bounds are supplied on the panel.
rules[,`:=`(y=c(3,2,1),col=c(P["blue"],P["yellow"],P["green"]))]
rules[,label:=sprintf("%.2f%%  [%.2f, %.2f]  n=%s",100*rate,100*lo,100*hi,format(n,big.mark=","))]
pc <- ggplot(rules,aes(y=y))+
  geom_vline(xintercept=.5,linetype="dashed",linewidth=.3,colour=P["grey"])+
  geom_segment(aes(x=0,xend=rate,yend=y,colour=rule),linewidth=3.2,lineend="butt")+
  geom_errorbar(aes(xmin=lo,xmax=hi),orientation="y",width=.13,linewidth=.55,colour=P["text"])+
  geom_text(aes(x=.02,y=y+.27,label=label),hjust=0,size=2.0,colour=P["text"])+
  scale_colour_manual(values=c("Nearest first"=unname(P["blue"]),"Earlier ETA first"=unname(P["yellow"]),"Earlier order first"=unname(P["green"])))+
  scale_y_continuous(breaks=3:1,labels=c("Nearest","Earlier ETA","Earlier order"),limits=c(.65,3.5),expand=c(0,0))+
  sc_pct+labs(tag="c",title="Alignment with priority rules",x="Share (%)",y=NULL)+
  theme(axis.line.y=element_blank(),axis.ticks.y=element_blank(),axis.text.y=element_text(size=6))

# Panel 1c. Segment colours belong to the competing principles, not to row position.
conf[,row:=3:1]
conf[,short:=c("Near / ETA","Near / Order","ETA / Order")]
segc <- rbindlist(list(conf[,.(row,short,part=rule_1,xmin=0,xmax=rate,share=rate,n)],conf[,.(row,short,part=rule_2,xmin=rate,xmax=1,share=1-rate,n)]))
segc[,fill:=fcase(part=="Nearest first",P["blue"],part=="Earlier ETA first",P["yellow"],default=P["green"])]
pd <- ggplot(segc)+geom_rect(aes(xmin=xmin,xmax=xmax,ymin=row-.16,ymax=row+.16,fill=part),colour="white",linewidth=.15)+
  geom_text(aes(x=(xmin+xmax)/2,y=row,label=sprintf("%.1f",100*share)),size=2,colour=P["text"])+
  geom_text(data=conf,aes(x=.5,y=row+.32,label=paste0("n=",format(n,big.mark=","))),size=2,colour=P["text"])+
  scale_fill_manual(values=c("Nearest first"=unname(P["blue"]),"Earlier ETA first"=unname(P["yellow"]),"Earlier order first"=unname(P["green"])))+
  scale_y_continuous(breaks=3:1,labels=c("Near / ETA","Near / Order","ETA / Order"),limits=c(.6,3.6),expand=c(0,0))+
  sc_pct+labs(tag="d",title="Choices when rules conflict",x="Share (%)",y=NULL)+
  theme(axis.line.y=element_blank(),axis.ticks.y=element_blank())

pb <- ggplot(dh,aes(x=bin_mid,y=count,fill=period))+
  geom_col(width=1,colour=NA)+geom_vline(xintercept=0,linewidth=.4,colour=P["text"])+
  scale_fill_manual(values=c("Before ETA"=unname(P["forest"]),"At or after ETA"=unname(P["gold"])))+
  scale_x_continuous(limits=c(-60,60),breaks=seq(-60,60,20),expand=c(0,0))+
  scale_y_continuous(expand=expansion(mult=c(0,.06)),labels=scales::label_comma())+
  labs(tag="b",title="Delivery time deviation",subtitle=sprintf("On time %.1f%%   |   5+ min early %.1f%%   |   n=%s",100*ds$on_time_rate[1],100*ds$early5[1],format(ds$n[1],big.mark=",")),x="Actual delivery - ETA (min)",y="Orders")+
  theme(legend.position="none",plot.subtitle=element_text(size=5.9,colour=P["text"]))

# Figure 2: negative = before deadline, positive = after deadline.
db_show <- db[is.finite(signed_mid)&signed_lower>=-30&signed_upper<=10]
p2a <- ggplot(db_show,aes(x=signed_mid,y=rate))+
  geom_hline(yintercept=.5,linetype="dashed",linewidth=.25,colour=P["grey"])+geom_vline(xintercept=0,linetype="dotted",linewidth=.3,colour=P["grey"])+
  geom_errorbar(aes(ymin=lo,ymax=hi),width=.4,linewidth=.35,colour=P["forest"])+
  geom_line(linewidth=.48,colour=P["gold"])+geom_point(size=1.45,colour=P["gold"])+
  scale_x_continuous(limits=c(-30,10),breaks=c(-30,-20,-10,0,10),expand=c(0,0))+
  scale_y_continuous(limits=c(0,1),breaks=c(0,.5,1),labels=c("0","50","100"),expand=c(0,0))+
  labs(tag="a",title="Observed deadline sensitivity",x="t0 - earlier ETA (min)",y="Earlier ETA first (%)")
ad[,model:=factor(model,levels=c("deadline_step","deadline_continuous","deadline_spline"),labels=c("Step","Piecewise","Spline"))]
p2b <- ggplot(ad,aes(x=deadline_state_min,y=prob,colour=model,fill=model,linetype=model))+
  geom_hline(yintercept=.5,linetype="dashed",linewidth=.25,colour=P["grey"])+geom_vline(xintercept=0,linetype="dotted",linewidth=.3,colour=P["grey"])+
  geom_ribbon(aes(ymin=lo,ymax=hi),alpha=.15,colour=NA,show.legend=FALSE)+geom_line(linewidth=.55)+
  scale_colour_manual(values=c(Step=unname(P["gold"]),Piecewise=unname(P["grey"]),Spline=unname(P["deep"])))+
  scale_fill_manual(values=c(Step=unname(P["yellow"]),Piecewise=unname(P["grid"]),Spline=unname(P["lightblue"])))+
  scale_linetype_manual(values=c(Step="solid",Piecewise="longdash",Spline="dotdash"))+
  scale_x_continuous(limits=c(-30,10),breaks=c(-30,-20,-10,0,10),expand=c(0,0))+
  scale_y_continuous(limits=c(0,1),breaks=c(0,.5,1),labels=c("0","50","100"),expand=c(0,0))+
  labs(tag="b",title="Adjusted deadline sensitivity",x="t0 - earlier ETA (min)",y="Earlier ETA first (%)",colour=NULL,linetype=NULL)+
  theme(legend.position=c(.20,.17),legend.text=element_text(size=5.2),legend.key.size=unit(2,"mm"),legend.background=element_blank())
wb_show <- wb[is.finite(mid)&upper<=45]
p2c <- ggplot()+geom_hline(yintercept=.5,linetype="dashed",linewidth=.25,colour=P["grey"])+
  geom_ribbon(data=wa[model=="All non-prebook and prebook"],aes(x=gap_min,ymin=lo,ymax=hi),fill=P["lightgreen"],alpha=.65)+
  geom_ribbon(data=wa[model=="Exclude prebook"],aes(x=gap_min,ymin=lo,ymax=hi),fill=P["lightblue"],alpha=.18)+
  geom_line(data=wa[model=="All non-prebook and prebook"],aes(x=gap_min,y=prob),linewidth=.55,colour=P["forest"])+
  geom_line(data=wa[model=="Exclude prebook"],aes(x=gap_min,y=prob),linewidth=.45,linetype="longdash",colour=P["deep"])+
  geom_errorbar(data=wb_show,aes(x=mid,ymin=lo,ymax=hi),width=.45,linewidth=.3,colour=P["forest"])+
  geom_point(data=wb_show,aes(x=mid,y=rate),size=1.2,shape=21,fill="white",colour=P["forest"])+
  scale_x_continuous(limits=c(0,45),breaks=c(0,15,30,45),expand=c(0,0))+
  scale_y_continuous(limits=c(0,.5),breaks=c(0,.25,.5),labels=c("0","25","50"),expand=c(0,0))+
  labs(tag="c",title="Accumulated priority",x="Order-time lead (min)",y="Earlier order first (%)")+
  annotate("text",x=42,y=.46,label="Dashed: no prebook",hjust=1,size=1.65,colour=P["deep"])
ec[,group:=ifelse(overtaken==1,"Overtaken","Served first")]
p2d <- ggplot(ec,aes(x=late_min,y=rate,colour=group,fill=group))+
  geom_ribbon(aes(ymin=lo,ymax=hi),alpha=.13,colour=NA)+geom_step(linewidth=.55)+
  scale_colour_manual(values=c("Overtaken"=unname(P["gold"]),"Served first"=unname(P["forest"])))+
  scale_fill_manual(values=c("Overtaken"=unname(P["cream"]),"Served first"=unname(P["lightgreen"])))+
  scale_x_continuous(limits=c(0,30),breaks=c(0,10,20,30),expand=c(0,0))+
  scale_y_continuous(limits=c(.75,1),breaks=c(.75,.85,1),labels=c("75","85","100"),expand=c(0,0))+
  labs(tag="d",title="Final lateness of earlier order",x="Late minutes (observed)",y="Cumulative share (%)")+
  theme(legend.position=c(.72,.25),legend.title=element_blank(),legend.text=element_text(size=5.4),legend.key.size=unit(2,"mm"),legend.background=element_blank())

g1 <- arrangeGrob(pa,pb,arrangeGrob(pc,pd,ncol=2,widths=c(1,1.05)),ncol=1,heights=c(.9,.85,1.15))
g2 <- arrangeGrob(p2a,p2b,p2c,p2d,ncol=2,widths=c(1,1),heights=c(1,1))
save_grob(g1,"figure01_competing_allocation_rules",183,160)
save_grob(g2,"figure02_dynamic_prioritization",183,115)
for(nm in c("pa","pb","pc","pd","p2a","p2b","p2c","p2d")) {
  x<-get(nm);n<-switch(nm,pa="figure01_panel_a",pb="figure01_panel_b",pc="figure01_panel_c",pd="figure01_panel_d",p2a="figure02_panel_a",p2b="figure02_panel_b",p2c="figure02_panel_c",p2d="figure02_panel_d")
  save_grob(as_grob(x),n,if(nm=="pa")183 else 90,if(nm=="pa")60 else 58)
}
cat("Phase 3 revision figures exported.\n")
