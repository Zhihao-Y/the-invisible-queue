# V4 presentation-only redraws from frozen aggregate source tables.
# Run from the CEC4000 project root. No model is fitted here.
options(stringsAsFactors=FALSE)
extra_lib <- Sys.getenv("CEC4000_R_LIB", unset="")
if(nzchar(extra_lib)) .libPaths(c(extra_lib,.libPaths()))
suppressPackageStartupMessages({library(data.table);library(ggplot2);library(gridExtra);library(grid);library(ragg)})
font <- systemfonts::match_fonts("Arial")$path[1]
stopifnot(grepl("Arial", basename(font), ignore.case=TRUE))
out <- "outputs/figures"
dir.create(out, recursive=TRUE, showWarnings=FALSE)
src3 <- "outputs/phase3_revision"
src5 <- "outputs/phase5"
P <- c(text="#333333", secondary="#849087", grey="#BFC8CD", grid="#E5E9E2",
       blue="#659DB5", deep="#426D88", lightblue="#C0DCE7",
       gold="#D5A32D", yellow="#F2C94C", cream="#F9E9AE",
       green="#83B579", forest="#477D63", lightgreen="#C6DCA3")
pt_mm <- function(x) x*25.4/72
line <- pt_mm(1.2); thin <- pt_mm(.6); dot <- pt_mm(3.5)
cap <- .09 # half-height in y-category units; 0.18 spans approximately 7.5 pt in matched panels
theme_set(theme_classic(base_size=9, base_family="Arial")+
 theme(text=element_text(family="Arial",face="plain",colour=P["text"]),
       axis.title=element_text(size=10,face="plain",colour=P["text"]),
       axis.text=element_text(size=9,face="plain",colour=P["text"]),
       axis.line=element_line(linewidth=thin,colour=P["text"]),
       axis.ticks=element_line(linewidth=thin,colour=P["text"]),
       legend.text=element_text(size=9,face="plain",colour=P["text"]),
       legend.title=element_blank(),legend.key.width=unit(7,"mm"),
       legend.key.height=unit(3.3,"mm"),legend.background=element_blank(),
       plot.tag=element_text(size=11.5,face="bold",colour=P["text"]),
       plot.tag.position=c(0,1),plot.title=element_blank(),plot.subtitle=element_blank(),
       plot.margin=margin(8,5,5,5,unit="mm"),panel.grid=element_blank()))
panel <- function(p, tag) p+labs(tag=tag)+theme(plot.title=element_blank(),plot.subtitle=element_blank())
arrange4 <- function(a,b,c,d, footer=NULL) {
  body <- arrangeGrob(a,b,c,d,ncol=2,widths=c(1,1),heights=c(1,1))
  if(is.null(footer)) body else arrangeGrob(body,footer,ncol=1,heights=unit.c(unit(1,"null"),unit(9,"mm")))
}
save_fig <- function(g,name) {
  pdf <- file.path(out,paste0(name,".pdf"));png <- file.path(out,paste0(name,".png"))
  if (identical(Sys.info()[["sysname"]],"Darwin")) {
    grDevices::quartz(type="pdf",file=pdf,width=180/25.4,height=135/25.4,bg="white")
  } else {
    grDevices::cairo_pdf(file=pdf,width=180/25.4,height=135/25.4,pointsize=9,
                         family="Arial",bg="white")
  }
  grid.newpage();grid.draw(g);dev.off()
  ragg::agg_png(png,width=4252,height=3189,units="px",res=600,background="white")
  grid.newpage();grid.draw(g);dev.off()
}
ref50 <- function() geom_hline(yintercept=50,linetype="dashed",colour=P["secondary"],linewidth=thin)
vline0 <- function() geom_vline(xintercept=0,linetype="dashed",colour=P["secondary"],linewidth=thin)
point <- function(col) geom_point(size=dot,shape=16,colour=col)

## Figure 1a: derive the fixed case locally; never publish its episode-level coordinates.
case_source <- fread("data/processed/two_order_episodes.csv.gz")
case_source[,`:=`(
  area=abs((recipient_A_lng-start_lng)*(recipient_B_lat-start_lat)-
           (recipient_B_lng-start_lng)*(recipient_A_lat-start_lat))*111.2^2*cos(start_lat*pi/180)/2,
  ax=(recipient_A_lng-start_lng)*111.2*cos(start_lat*pi/180),
  bx=(recipient_B_lng-start_lng)*111.2*cos(start_lat*pi/180),
  ay=(recipient_A_lat-start_lat)*111.2,
  by=(recipient_B_lat-start_lat)*111.2)]
case_source[,`:=`(xspan=pmax(0,ax,bx)-pmin(0,ax,bx),
                   yspan=pmax(0,ay,by)-pmin(0,ay,by))]
example <- case_source[area>1 & xspan>2 & yspan>1 & xspan/yspan>1.6 & xspan/yspan<2.3 &
  delta_D_km>.4 & delta_D_km<.6 & slack_A_min-slack_B_min>10 &
  d_start_A_km>.3 & d_start_B_km>.3 & d_start_A_km<4 & d_start_B_km<4 &
  d_AB_km>.4 & d_AB_km<4][order(abs(delta_D_km-.5),episode_id)][1]
stopifnot(nrow(example)==1L)
case <- data.table(point=c("S","A","B"),xr=c(0,example$ax,example$bx),
                   yr=c(0,example$ay,example$by))
timing <- data.table(candidate_AB_km=example$D_AB_km,
                     candidate_BA_km=example$D_BA_km)
rm(case_source,example)
getxy <- function(label,offset=0) {r<-case[point==label];c(r$xr+offset,r$yr)}
make_route <- function(seq,offset,route) {
  from <- seq[-length(seq)];to<-seq[-1]
  a<-t(sapply(from,getxy,offset=offset));b<-t(sapply(to,getxy,offset=offset))
  data.frame(route=route,x=a[,1],y=a[,2],xe=b[,1],ye=b[,2])
}
routes<-rbind(make_route(c("S","A","B"),0,"Alternative"),make_route(c("S","B","A"),3.6,"Observed"))
nodes<-rbind(transform(case,x=xr,y=yr,route="Alternative"),transform(case,x=xr+3.6,y=yr,route="Observed"))
nodes$label<-ifelse(nodes$point=="S","Start",nodes$point)
case_labels<-data.frame(x=c(.8,4.4),y=c(1.05,1.05),
 label=c(sprintf("Alternative  %.2f km",timing$candidate_AB_km[1]),
         sprintf("Observed  %.2f km",timing$candidate_BA_km[1])))
p1a<-ggplot()+
 geom_segment(data=routes,aes(x=x,y=y,xend=xe,yend=ye,colour=route),
              linewidth=line,arrow=arrow(type="closed",length=unit(2.2,"mm")))+
 geom_point(data=nodes,aes(x=x,y=y),size=2.1,shape=21,fill="white",colour=P["text"],stroke=thin)+
 geom_text(data=nodes,aes(x=x,y=y,label=label),vjust=ifelse(nodes$point=="A",1.7,-.8),
           size=pt_mm(9),colour=P["text"],family="Arial",fontface="plain")+
 geom_text(data=case_labels,aes(x=x,y=y,label=label),size=pt_mm(9),
           colour=P["text"],family="Arial",fontface="plain")+
 scale_colour_manual(values=c(Alternative=unname(P["deep"]),Observed=unname(P["gold"])),guide="none")+
 coord_cartesian(xlim=c(-.35,6.65),ylim=c(-1.35,1.28),expand=FALSE,clip="off")+
 theme_void(base_family="Arial")+
 theme(text=element_text(family="Arial",face="plain",colour=P["text"]),
       plot.tag=element_text(size=11.5,face="bold",colour=P["text"]),
       plot.tag.position=c(0,1),plot.margin=margin(8,5,5,5,unit="mm"))+
 labs(tag="a")

## Figure 1b: same 1-min bin centres and counts; 92% visual width only.
hist <- fread(file.path(src3,"source_data/delivery_deviation_histogram.csv"))
hist[,colour:=ifelse(bin_left<0,"Before ETA","After ETA")]
p1b<-ggplot(hist,aes(x=bin_mid,y=count,fill=colour))+
 geom_col(width=.92,colour=NA)+vline0()+
 scale_fill_manual(values=c("Before ETA"=unname(P["grey"]),"After ETA"=unname(P["gold"])),guide="none")+
 scale_x_continuous(limits=c(-60,60),breaks=c(-60,-30,0,30,60),expand=c(0,0))+
 scale_y_continuous(breaks=c(0,10000,20000,30000),limits=c(0,30000),labels=scales::label_comma(),expand=c(0,0))+
 labs(x="Actual delivery - ETA (min)",y="Orders")
p1b<-panel(p1b,"b")

## Figure 1c: exact rider-clustered intervals and labelled point estimates.
rules<-fread(file.path(src3,"tables/rules.csv"))
rules[,`:=`(label=c("Proximity","Earlier ETA","FCFS"),row=c(3,2,1),
           colour=c(P["deep"],P["gold"],P["forest"]))]
rule_labels<-setNames(rules$label,rules$row)
p1c<-ggplot(rules,aes(y=row))+
 geom_vline(xintercept=50,linetype="dashed",colour=P["secondary"],linewidth=thin)+
 geom_segment(aes(x=lo*100,xend=hi*100,yend=row),linewidth=thin,colour=P["text"])+
 geom_segment(aes(x=lo*100,xend=lo*100,y=row-cap,yend=row+cap),linewidth=thin,colour=P["text"])+
 geom_segment(aes(x=hi*100,xend=hi*100,y=row-cap,yend=row+cap),linewidth=thin,colour=P["text"])+
 geom_point(aes(x=rate*100,colour=label),size=dot,shape=16)+
 geom_text(aes(x=rate*100+2.4,label=sprintf("%.1f%%",rate*100)),hjust=0,
           size=pt_mm(9),family="Arial",fontface="plain",colour=P["text"])+
 scale_colour_manual(values=setNames(rules$colour,rules$label),guide="none")+
 scale_x_continuous(limits=c(45,90),breaks=c(50,60,70,80,90),expand=c(0,0))+
 scale_y_continuous(limits=c(.5,3.5),breaks=c(3,2,1),labels=rules$label,expand=c(0,0))+
 labs(x="Rule alignment (%)",y=NULL)+theme(axis.line.y=element_blank(),axis.ticks.y=element_blank())
p1c<-panel(p1c,"c")

## Figure 1d: original pairwise conflict proportions.
conf<-fread(file.path(src3,"tables/rule_conflicts.csv"))
first<-c("Proximity","Proximity","Earlier ETA");second<-c("Earlier ETA","FCFS","FCFS")
lab<-c("Proximity / ETA","Proximity / FCFS","ETA / FCFS")
shares<-rbind(data.frame(row=rep(3:1,each=2),rule=as.vector(rbind(first,second)),
                         part=rep(1:2,3),share=as.vector(rbind(conf$rate*100,(1-conf$rate)*100))))
setDT(shares)
shares[,start:=ifelse(part==1,0,100-share)];shares[,end:=start+share]
p1d<-ggplot(shares)+geom_rect(aes(xmin=start,xmax=end,ymin=row-.22,ymax=row+.22,fill=rule),colour=NA)+
 geom_text(aes(x=(start+end)/2,y=row,label=sprintf("%.1f",share)),
           size=pt_mm(9),family="Arial",fontface="plain",colour=P["text"])+
 scale_fill_manual(values=c(Proximity=unname(P["blue"]),"Earlier ETA"=unname(P["gold"]),FCFS=unname(P["green"])),guide="none")+
 scale_x_continuous(limits=c(0,100),breaks=c(0,50,100),expand=c(0,0))+
 scale_y_continuous(limits=c(.5,3.5),breaks=c(3,2,1),labels=lab,expand=c(0,0))+
 labs(x="Choice share (%)",y=NULL)+theme(axis.line.y=element_blank(),axis.ticks.y=element_blank())
p1d<-panel(p1d,"d")
save_fig(arrange4(p1a,p1b,p1c,p1d),"figure01")

## Figure 2a: linear interpolation only between consecutive binned pointwise CIs.
db<-fread(file.path(src3,"source_data/figure02a_deadline_bins_final.csv"))
db<-db[is.finite(signed_mid)&signed_lower>=-30&signed_upper<=10][order(signed_mid)]
stopifnot(nrow(db)>2,all(is.finite(db$lo)),all(is.finite(db$hi)))
p2a<-ggplot(db,aes(x=signed_mid))+
 geom_hline(yintercept=50,linetype="dashed",colour=P["secondary"],linewidth=thin)+vline0()+
 geom_ribbon(aes(ymin=lo*100,ymax=hi*100),fill=P["gold"],alpha=.20,colour=NA)+
 geom_line(aes(y=rate*100),linewidth=line,colour=P["gold"])+
 geom_point(aes(y=rate*100),size=dot,shape=16,colour=P["gold"])+
 scale_x_continuous(limits=c(-30,10),breaks=c(-30,-20,-10,0,10),expand=c(0,0))+
 scale_y_continuous(limits=c(0,100),breaks=c(0,50,100),expand=c(0,0))+
 labs(x="Time relative to earlier ETA (min)",y="Earlier ETA first (%)")
p2a<-panel(p2a,"a")

## Figure 2b: saved adjusted probabilities and their true pointwise CIs.
ad<-fread(file.path(src3,"source_data/figure02b_adjusted_deadline_final.csv"))
ad[,model:=factor(model,levels=c("deadline_step","deadline_continuous","deadline_spline"),
                 labels=c("Step","Piecewise","Spline"))]
p2b<-ggplot(ad,aes(x=deadline_state_min,y=prob*100,colour=model,fill=model,linetype=model,group=model))+
 geom_hline(yintercept=50,linetype="dashed",colour=P["secondary"],linewidth=thin)+vline0()+
 geom_ribbon(aes(ymin=lo*100,ymax=hi*100),alpha=.20,colour=NA,show.legend=FALSE)+
 geom_line(linewidth=line)+
 scale_colour_manual(values=c(Step=unname(P["gold"]),Piecewise=unname(P["secondary"]),Spline=unname(P["deep"])))+
 scale_fill_manual(values=c(Step=unname(P["cream"]),Piecewise=unname(P["grey"]),Spline=unname(P["lightblue"])))+
 scale_linetype_manual(values=c(Step="solid",Piecewise="dashed",Spline="dotdash"))+
 guides(colour=guide_legend(ncol=1,override.aes=list(linewidth=line)),linetype="none")+
 scale_x_continuous(limits=c(-30,10),breaks=c(-30,-20,-10,0,10),expand=c(0,0))+
 scale_y_continuous(limits=c(0,100),breaks=c(0,50,100),expand=c(0,0))+
 labs(x="Time relative to earlier ETA (min)",y="Earlier ETA first (%)")+
 theme(legend.position=c(.62,.84),legend.justification=c(0,1))
p2b<-panel(p2b,"b")

## Figure 2c: existing binned points and two saved nonlinear fits.
wb<-fread(file.path(src3,"source_data/figure02c_waiting_bins_final.csv"))
wb<-wb[is.finite(mid)&upper<=45]
wa<-fread(file.path(src3,"source_data/figure02c_waiting_nonlinear.csv"))
wa[,model:=factor(model,levels=c("All non-prebook and prebook","Exclude prebook"),
                 labels=c("Full sample","No prebooking"))]
p2c<-ggplot(wa,aes(x=gap_min,y=prob*100,colour=model,fill=model,linetype=model,group=model))+
 geom_ribbon(aes(ymin=lo*100,ymax=hi*100),alpha=.20,colour=NA,show.legend=FALSE)+
 geom_line(linewidth=line)+
 geom_segment(data=wb,aes(x=mid,xend=mid,y=lo*100,yend=hi*100),
              inherit.aes=FALSE,colour=P["forest"],linewidth=thin)+
 geom_point(data=wb,aes(x=mid,y=rate*100),inherit.aes=FALSE,
            colour=P["forest"],size=dot,shape=16)+
 scale_colour_manual(values=c("Full sample"=unname(P["forest"]),"No prebooking"=unname(P["forest"])))+
 scale_fill_manual(values=c("Full sample"=unname(P["lightgreen"]),"No prebooking"=unname(P["lightgreen"])))+
 scale_linetype_manual(values=c("Full sample"="solid","No prebooking"="dashed"))+
 guides(colour="none",linetype=guide_legend(ncol=1,override.aes=list(colour=P["forest"],linewidth=line)))+
 scale_x_continuous(limits=c(0,45),breaks=c(0,15,30,45),expand=c(0,0))+
 scale_y_continuous(limits=c(0,50),breaks=c(0,25,50),expand=c(0,0))+
 labs(x="Order-time lead (min)",y="Earlier order first (%)")+
 theme(legend.position=c(.7,.85),legend.justification=c(.5,.5))
p2c<-panel(p2c,"c")

## Figure 2d: step line and stepwise pointwise-CI ribbons, no interpolation.
ec<-fread(file.path(src3,"source_data/figure02d_lateness_ecdf.csv"))
ec<-ec[late_min>=0&late_min<=30]
ec[,group:=ifelse(overtaken==1,"Overtaken","Served first")]
step_ribbon<-function(z){z<-z[order(late_min)];n<-nrow(z)
  data.frame(late_min=as.vector(rbind(z$late_min[-n],z$late_min[-1])),
             lo=rep(z$lo[-n],each=2),hi=rep(z$hi[-n],each=2),group=z$group[1])}
ec_band<-rbindlist(lapply(split(ec,ec$group),step_ribbon))
p2d<-ggplot(ec,aes(x=late_min,y=rate*100,colour=group,group=group))+
 geom_ribbon(data=ec_band,aes(x=late_min,ymin=lo*100,ymax=hi*100,fill=group,group=group),
             inherit.aes=FALSE,alpha=.20,colour=NA)+
 geom_step(linewidth=line,direction="hv")+
 scale_colour_manual(values=c("Served first"=unname(P["deep"]),Overtaken=unname(P["gold"])))+
 scale_fill_manual(values=c("Served first"=unname(P["lightblue"]),Overtaken=unname(P["cream"])))+
 guides(colour=guide_legend(ncol=1),fill="none")+
 scale_x_continuous(limits=c(0,30),breaks=c(0,10,20,30),expand=c(0,0))+
 scale_y_continuous(limits=c(75,100),breaks=c(75,80,85,90,95,100),expand=c(0,0))+
 labs(x="Observed lateness (min)",y="Cumulative share (%)")+
 theme(legend.position=c(.72,.27),legend.justification=c(.5,.5))
p2d<-panel(p2d,"d")
save_fig(arrange4(p2a,p2b,p2c,p2d),"figure02")

## Figure 3: same saved support grid and 50% boundaries; V4 typography/line styling.
g<-fread(file.path(src5,"source_data/figure03_competition_grid.csv"))
b<-fread(file.path(src5,"source_data/figure03_boundaries.csv"))
goal<-fread(file.path(src5,"source_data/figure03d_goal_conflict.csv"))
g[,`:=`(support_a=as.logical(support_a),support_b=as.logical(support_b),support_c=as.logical(support_c))]
xy3<-list(scale_x_continuous(breaks=c(0,400,800,1200),expand=c(0,0)),
          scale_y_continuous(breaks=c(0,2,4,6,8),expand=c(0,0)),
          coord_cartesian(xlim=c(0,1200),ylim=c(0,8),expand=FALSE),
          labs(x="Additional distance (m)",y="Predicted tardiness avoided (min)"),
          theme(axis.title.y=element_text(size=8,face="plain",margin=margin(r=4)),
                plot.tag.position=c(-.015,1.06)))
fill3<-c(Commitment=unname(P["cream"]),Efficiency=unname(P["lightblue"]),Change=unname(P["lightgreen"]))
g1<-g[support_a==TRUE];g1[,area:=ifelse(p_M2>=.5,"Commitment","Efficiency")]
b1<-b[curve%in%c("M1 fixed","M2 nonlinear")]
b1[,legend:=factor(curve,levels=c("M1 fixed","M2 nonlinear"),labels=c("Fixed weights (M1)","Nonlinear (M2)"))]
p3a<-ggplot(g1,aes(additional_distance_m,tardiness_avoided_min))+
 geom_tile(aes(fill=area),width=25,height=.1,alpha=.72)+
 geom_line(data=b1,aes(x=additional_distance_m,y=tardiness_avoided_min,linetype=legend),
           inherit.aes=FALSE,colour=P["text"],linewidth=line)+
 scale_fill_manual(values=fill3,guide="none")+
 scale_linetype_manual(values=c("Fixed weights (M1)"="dashed","Nonlinear (M2)"="solid"))+
 xy3+theme(legend.position="top",legend.justification="left",legend.box.margin=margin(0,0,0,0),
           legend.margin=margin(0,0,0,0))+guides(linetype=guide_legend(ncol=1,byrow=TRUE))
p3a<-panel(p3a,"a")
g2<-g[support_b==TRUE];g2[,area:=fifelse(class_b=="Reversal","Change",
                                         fifelse(class_b=="Commitment in both","Commitment","Efficiency"))]
b2<-b[grepl("^Deadline",curve)]
b2[,legend:=factor(curve,levels=c("Deadline -15.3 min","Deadline -8.7 min"),
                   labels=c("Earlier deadline in 15.3 min","Earlier deadline in 8.7 min"))]
p3b<-ggplot(g2,aes(additional_distance_m,tardiness_avoided_min))+
 geom_tile(aes(fill=area),width=25,height=.1,alpha=.72)+
 geom_line(data=b2,aes(x=additional_distance_m,y=tardiness_avoided_min,linetype=legend),
           inherit.aes=FALSE,colour=P["text"],linewidth=line)+
 scale_fill_manual(values=fill3,guide="none")+
 scale_linetype_manual(values=c("Earlier deadline in 15.3 min"="dashed","Earlier deadline in 8.7 min"="solid"))+
 xy3+theme(legend.position="top",legend.justification="left",legend.box.margin=margin(0,0,0,0),
           legend.margin=margin(0,0,0,0))+guides(linetype=guide_legend(ncol=1,byrow=TRUE))
p3b<-panel(p3b,"b")
g3<-g[support_c==TRUE];g3[,area:=fifelse(class_c=="FCFS changes predicted winner","Change",
                                         fifelse(class_c=="Commitment in both","Commitment","Efficiency"))]
b3<-b[grepl("^FCFS",curve)]
b3[,legend:=factor(curve,levels=c("FCFS supports efficiency","FCFS supports commitment"),
                   labels=c("Earlier order favoured by efficiency","Earlier order favoured by commitment"))]
p3c<-ggplot(g3,aes(additional_distance_m,tardiness_avoided_min))+
 geom_tile(aes(fill=area),width=25,height=.1,alpha=.72)+
 geom_line(data=b3,aes(x=additional_distance_m,y=tardiness_avoided_min,linetype=legend),
           inherit.aes=FALSE,colour=P["text"],linewidth=line)+
 scale_fill_manual(values=fill3,guide="none")+
 scale_linetype_manual(values=c("Earlier order favoured by efficiency"="dashed",
                                "Earlier order favoured by commitment"="solid"))+
 xy3+theme(legend.position="top",legend.justification="left",legend.box.margin=margin(0,0,0,0),
           legend.margin=margin(0,0,0,0))+guides(linetype=guide_legend(ncol=1,byrow=TRUE))
p3c<-panel(p3c,"c")
goal[,`:=`(row=c(3,2,1),label=c("Observed","M4: fitted","M4: standardised"))]
p3d<-ggplot(goal,aes(y=row))+
 geom_vline(xintercept=50,linetype="dashed",colour=P["secondary"],linewidth=thin)+
 geom_segment(aes(x=ci_low*100,xend=ci_high*100,yend=row),colour=P["text"],linewidth=thin)+
 geom_segment(aes(x=ci_low*100,xend=ci_low*100,y=row-cap,yend=row+cap),colour=P["text"],linewidth=thin)+
 geom_segment(aes(x=ci_high*100,xend=ci_high*100,y=row-cap,yend=row+cap),colour=P["text"],linewidth=thin)+
 geom_point(aes(x=probability*100),size=dot,shape=16,colour=P["gold"])+
 geom_text(aes(x=probability*100,label=sprintf("%.1f%%",probability*100)),vjust=-1,
           size=pt_mm(9),family="Arial",fontface="plain",colour=P["text"])+
 scale_x_continuous(limits=c(45,90),breaks=c(50,60,70,80,90),expand=c(0,0))+
 scale_y_continuous(limits=c(.5,3.5),breaks=c(3,2,1),labels=goal$label,expand=c(0,0))+
 labs(x="Minimum-tardiness choice (%)",y=NULL)+theme(axis.line.y=element_blank(),axis.ticks.y=element_blank())
p3d<-panel(p3d,"d")
region_legend<-grobTree(
 rectGrob(x=unit(c(10,57,99,138),"mm"),y=unit(4.5,"mm"),width=unit(4,"mm"),height=unit(4,"mm"),
          gp=gpar(fill=c(P["cream"],P["lightblue"],P["lightgreen"],"white"),col=c(NA,NA,NA,P["secondary"]))),
 textGrob(c("Commitment","Efficiency","Priority change","Insufficient support"),
          x=unit(c(14,61,103,142),"mm"),y=unit(4.5,"mm"),just="left",
          gp=gpar(fontfamily="Arial",fontsize=9,col=P["text"])))
save_fig(arrange4(p3a,p3b,p3c,p3d,footer=region_legend),"figure03")
cat("V4 redraws exported to ",out,"\n")
