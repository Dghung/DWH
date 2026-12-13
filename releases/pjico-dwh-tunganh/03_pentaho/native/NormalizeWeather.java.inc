import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Pattern;

private final int GRAIN=0, ORDINAL=1, OBSERVED=2, SUBJECT=3, COR=4, PRIORITY=5,
    TEMP=6, DEW=7, HUMIDITY=8, RAIN=9, WIND=10, RAW=11, REASON=12, COUNT=13;
private final String[] fields = {"Grain","LineOrdinal","ObservedText","Subject","Correction","Priority",
    "Temperature","Dewpoint","Humidity","Rain","Wind","RawObservation","RejectReason","InputCount"};
private final Pattern correction = Pattern.compile("(?:^|\\s)COR(?=\\s|$)",Pattern.CASE_INSENSITIVE);
private final LocalDateTime now = LocalDateTime.now(ZoneOffset.UTC);

private final boolean xmlInput=false;
private final StringBuilder csvContent=new StringBuilder();
private final List<Object[]> records=new ArrayList<Object[]>();
private String file, hash;
private int xmlOrdinal;

public boolean processRow(StepMetaInterface smi, StepDataInterface sdi) throws KettleException {
    Object[] input=getRow();
    String feed=getVariable("METAR_FEED","NP").toUpperCase(Locale.ROOT);
    if (input!=null) {
        if (file==null) {
            file=get(Fields.In,xmlInput?"XmlInputPath":"filename").getString(input);
            hash=get(Fields.In,xmlInput?"XmlInputHash":"FileHash").getString(input);
        }
        if (xmlInput) xmlRecord(input);
        else {
            String line=get(Fields.In,"CsvLine").getString(input);
            if (line!=null) csvContent.append(line);
            csvContent.append('\n');
        }
        return true;
    }
    if (file!=null) emit(feed);
    setOutputDone();
    return false;
}

private void emit(String feed) throws KettleException {
    if (!xmlInput) {
        String text=csvContent.toString();
        if (!text.isEmpty() && text.charAt(0)==0xfeff) text=text.substring(1);
        readCsv(records,text,"NP".equals(feed));
    }
    if (records.isEmpty()) reject(records,0,null,"No usable observations");
    String location=getVariable("NP_LOCATION","");
    if ("NP".equals(feed)) {
        java.util.regex.Matcher match=Pattern.compile("(?i)(?:^|[\\\\/])np_(N\\d{2}-\\d{2})_").matcher(file);
        if (match.find()) {
            if (!location.isEmpty() && !location.equalsIgnoreCase(match.group(1)))
                throw new KettleException("NP location parameter disagrees with filename");
            location=match.group(1).toUpperCase(Locale.ROOT);
        }
    }
    Map<String,Long> inputCounts = new HashMap<String,Long>();
    for (Object[] record : records) {
        String key=(String)record[GRAIN];
        Long found=(Long)inputCounts.get(key);
        inputCounts.put(key,Long.valueOf(found==null ? 1 : found.longValue()+1));
    }
    for (Object[] record : records) {
        record[COUNT]=inputCounts.get(record[GRAIN]);
        Object[] output=new Object[data.outputRowMeta.size()];
        for (int i=0;i<fields.length;i++) get(Fields.Out,fields[i]).setValue(output,record[i]);
        get(Fields.Out,"StagedFilePath").setValue(output,file);
        get(Fields.Out,"StagedDigest").setValue(output,hash);
        get(Fields.Out,"FactSourceCode").setValue(output,"NP".equals(feed)?"NP":"METAR");
        get(Fields.Out,"LookupLocationCode").setValue(output,location);
        get(Fields.Out,"LookupLocationDate").setValue(output,record[OBSERVED]==null ? null :
            java.sql.Date.valueOf(LocalDateTime.parse((String)record[OBSERVED]).plusHours(7).toLocalDate()));
        putRow(data.outputRowMeta,output);
    }
}

private void readCsv(List<Object[]> out,String content,boolean np) {
    Map<String,Integer> columns=null;
    String[] lines=content.split("\\r?\\n");
    for (int i=0;i<lines.length;i++) {
        String line=lines[i].trim();
        if (line.isEmpty()) continue;
        try {
            if (np && columns==null && line.matches("(?i)^Dates.*\\b(?:LST|Local Solar Time)\\b.*"))
                throw new IllegalArgumentException("NASA POWER file must use UTC");
            if (columns==null && !(np ? line.matches("(?i)^\\\"?YEAR\\\"?,.*") : line.matches("(?i)^\\\"?station\\\"?,.*"))) continue;
            List<String> cells=csv(line);
            if (columns==null) {
                Map<String,Integer> candidate=new HashMap<String,Integer>();
                for (int n=0;n<cells.size();n++) {
                    if (candidate.put(((String)cells.get(n)).toUpperCase(Locale.ROOT),Integer.valueOf(n))!=null)
                        throw new IllegalArgumentException("Repeated CSV column");
                }
                String[] required=np ? new String[]{"YEAR","MO","DY","HR","T2M","RH2M","PRECTOTCORR","WS10M"}
                    : new String[]{"STATION","VALID","TMPF","DWPF","RELH","SKNT","METAR"};
                for (String key:required) if (!candidate.containsKey(key))
                    throw new IllegalArgumentException("Missing CSV column "+key);
                columns=candidate;
                continue;
            }
            if (columns.size()!=cells.size()) throw new IllegalArgumentException("Unexpected CSV column count");
            if (np) {
                LocalDateTime hour=LocalDateTime.of(Integer.parseInt(cell(columns,cells,"YEAR")),
                    Integer.parseInt(cell(columns,cells,"MO")),Integer.parseInt(cell(columns,cells,"DY")),
                    Integer.parseInt(cell(columns,cells,"HR")),0);
                add(out,i+1,hour,"NP",false,cell(columns,cells,"T2M"),null,cell(columns,cells,"RH2M"),
                    cell(columns,cells,"PRECTOTCORR"),cell(columns,cells,"WS10M"),0,line);
            } else {
                LocalDateTime observed=LocalDateTime.parse(cell(columns,cells,"VALID").replace(' ','T'));
                boolean inches=!columns.containsKey("P01M")&&columns.containsKey("P01I");
                String rain=cell(columns,cells,inches?"P01I":"P01M");
                String raw=cell(columns,cells,"METAR");
                add(out,i+1,observed,cell(columns,cells,"STATION"),correction.matcher(raw).find(),
                    cell(columns,cells,"TMPF"),cell(columns,cells,"DWPF"),cell(columns,cells,"RELH"),rain,
                    cell(columns,cells,"SKNT"),inches?2:1,line);
            }
        } catch (Exception invalid) {
            reject(out,i+1,line,invalid.toString());
        }
    }
    if (columns==null && out.isEmpty()) reject(out,0,null,"CSV header not found");
}

private List<String> csv(String line) {
    List<String> cells=new ArrayList<String>();
    StringBuilder cell=new StringBuilder();
    boolean inQuotes=false;
    for (int i=0;i<line.length();i++) {
        char c=line.charAt(i);
        if (c=='"') {
            if (inQuotes && i+1<line.length() && line.charAt(i+1)=='"') { cell.append(c); i++; }
            else inQuotes=!inQuotes;
        } else if (c==',' && !inQuotes) {
            cells.add(cell.toString().trim()); cell.setLength(0);
        } else cell.append(c);
    }
    if (inQuotes) throw new IllegalArgumentException("Unterminated CSV field");
    cells.add(cell.toString().trim());
    return cells;
}

private String cell(Map<String,Integer> columns,List<String> row,String name) {
    Integer index=(Integer)columns.get(name);
    return index==null ? null : (String)row.get(index.intValue());
}

private void xmlRecord(Object[] input) throws KettleException {
    String raw=get(Fields.In,"xml_raw_text").getString(input);
    xmlOrdinal++;
    try {
        LocalDateTime observed=OffsetDateTime.parse(get(Fields.In,"xml_observation_time").getString(input))
            .withOffsetSameInstant(ZoneOffset.UTC).toLocalDateTime();
        add(records,xmlOrdinal,observed,get(Fields.In,"xml_station_id").getString(input),raw!=null && correction.matcher(raw).find(),
            get(Fields.In,"xml_temp_c").getString(input),get(Fields.In,"xml_dewpoint_c").getString(input),null,
            get(Fields.In,"xml_precip_in").getString(input),get(Fields.In,"xml_wind_speed_kt").getString(input),3,raw);
    } catch (Exception invalid) {
        reject(records,xmlOrdinal,raw,invalid.toString());
    }
}

private BigDecimal measure(String value) {
    if (value==null || value.trim().isEmpty() || "M".equalsIgnoreCase(value) || "NA".equalsIgnoreCase(value)
        || "NULL".equalsIgnoreCase(value)) return null;
    if ("T".equalsIgnoreCase(value)) return BigDecimal.ZERO;
    BigDecimal result=new BigDecimal(value.trim());
    return result.compareTo(BigDecimal.valueOf(-999))==0 ? null : result;
}

private BigDecimal scaled(BigDecimal value,int scale, double min,double max,String label) {
    if (value==null) return null;
    BigDecimal rounded=value.setScale(scale,RoundingMode.HALF_UP);
    if (rounded.compareTo(BigDecimal.valueOf(min))<0 || rounded.compareTo(BigDecimal.valueOf(max))>0)
        throw new IllegalArgumentException(label+" outside measurement range");
    return rounded;
}

private BigDecimal convert(BigDecimal value,String factor) {
    return value==null ? null : value.multiply(new BigDecimal(factor));
}

private BigDecimal celsius(BigDecimal value) {
    return value==null ? null : value.subtract(BigDecimal.valueOf(32)).multiply(BigDecimal.valueOf(5))
        .divide(BigDecimal.valueOf(9),10,RoundingMode.HALF_UP);
}

private void add(List<Object[]> out,int line,LocalDateTime observed,String subject,boolean cor,
    String t,String d,String rh,String r,String w,int format,String raw) {
    boolean np=format==0;
    if (observed.isAfter(now) || (!np && observed.getMinute()!=0 && observed.getMinute()!=30)) return;
    if (!np && (subject==null || !subject.matches("[A-Z0-9]{4}"))) throw new IllegalArgumentException("Invalid ICAO station");
    BigDecimal temp=measure(t),dew=measure(d),humidity=measure(rh),rain=measure(r),wind=measure(w);
    if (format==1 || format==2) { temp=celsius(temp); dew=celsius(dew); }
    if (format==2 || format==3) rain=convert(rain,"25.4");
    if (!np) wind=convert(wind,"0.514444");
    if (!np && humidity==null && temp!=null && dew!=null) {
        double a=17.625,b=243.04,dd=dew.doubleValue(),tt=temp.doubleValue();
        humidity=BigDecimal.valueOf(Math.max(0,Math.min(100,100*Math.exp(a*dd/(b+dd)-a*tt/(b+tt)))));
    }
    temp=scaled(temp,2,-9999.99,9999.99,"Temperature");
    dew=scaled(dew,2,-9999.99,9999.99,"Dewpoint");
    humidity=scaled(humidity,2,0,100,"Humidity");
    rain=scaled(rain,3,0,9999999.999,"Precipitation");
    wind=scaled(wind,3,0,99999.999,"Wind speed");
    long priority=0;
    if (np) {
        for (Object value : new Object[]{temp,humidity,rain,wind}) if (value!=null) priority++;
    } else {
        priority=(observed.getMinute()==0 ? 4 : 0)+(cor ? 2 : 0);
    }
    out.add(new Object[]{subject+"|"+observed.truncatedTo(ChronoUnit.HOURS),Long.valueOf(line),
        observed.format(DateTimeFormatter.ofPattern("uuuu-MM-dd'T'HH:mm:ss")),subject,Boolean.valueOf(cor),Long.valueOf(priority),temp,dew,humidity,rain,wind,raw,null,null});
}

private void reject(List<Object[]> out,int line,String raw,String reason) {
    out.add(new Object[]{"reject|"+line,Long.valueOf(line),null,null,Boolean.FALSE,Long.valueOf(0),
        null,null,null,null,null,raw,"Line "+line+": "+reason,null});
}
