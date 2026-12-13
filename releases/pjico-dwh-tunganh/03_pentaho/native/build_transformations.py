"""Embed the shared weather Java steps in the two Pentaho transformations."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape

HERE = Path(__file__).resolve().parent
TRANSFORMATIONS = HERE.parent / "Transformations"
OM = (TRANSFORMATIONS / "T_LOAD_OM_HOURLY.ktr").read_text(encoding="utf-8")
SORT = re.search(r"  <step>\s*<name>SORT_OM_GRAIN</name>.*?</step>", OM, re.S)[0]
UNIQUE = re.search(r"  <step>\s*<name>UNIQUE_OM_GRAIN</name>.*?</step>", OM, re.S)[0]
CONNECTION = re.search(r"  <connection>.*?</connection>", OM, re.S)[0]
stages = ("Resolve input parameters","Build staging file path","Calculate file SHA-1",
          "Read and normalize weather file","Sort weather reports","Unique weather reports",
          "Prepare Hourly changes","Insert or update Hourly")
keys = ("DateKey","HourKey","LocationKey","SourceKey")
measures = ("Temperature_C","Dewpoint_C","Humidity_Pct","Precip_mm","WindSpeed_ms")
integers = keys+("DataFlagKey","LoadDateKey","BatchId_DD")
weather_types = (("Grain","String"),("LineOrdinal","Integer"),("ObservedText","String"),("Subject","String"),
                 ("Correction","Boolean"),("Priority","Integer"),("Temperature","BigNumber"),("Dewpoint","BigNumber"),
                 ("Humidity","BigNumber"),("Rain","BigNumber"),("Wind","BigNumber"),("RawObservation","String"),
                 ("RejectReason","String"),("InputCount","Integer"),("StagedFilePath","String"),("StagedDigest","String"),
                 ("FactSourceCode","String"),("LookupLocationCode","String"),("LookupLocationDate","Date"))

def place(step,x,y=144):
    return re.sub(r"<GUI>.*?</GUI>", f"<GUI><xloc>{x}</xloc><yloc>{y}</yloc><draw>Y</draw></GUI>",step,count=1,flags=re.S)

def java_step(name, source, types, x):
    fields = "".join(f"<field><field_name>{field}</field_name><field_type>{typ}</field_type>"
                     "<field_length>-1</field_length><field_precision>-1</field_precision></field>" for field,typ in types)
    return f"""  <step>
    <name>{name}</name><type>UserDefinedJavaClass</type><copies>1</copies>
    <definitions><definition><class_type>TRANSFORM_CLASS</class_type><class_name>Processor</class_name>
      <class_source><![CDATA[
{source}
      ]]></class_source>
    </definition></definitions>
    <fields>{fields}</fields><GUI><xloc>{x}</xloc><yloc>144</yloc><draw>Y</draw></GUI>
  </step>"""

def sorting():
    fields=""
    for name, ascending in [("Grain","Y"),("Priority","N"),("LineOrdinal","N")]:
        fields+=f"<field><name>{name}</name><ascending>{ascending}</ascending><case_sensitive>Y</case_sensitive><collator_enabled>N</collator_enabled><presorted>N</presorted></field>"
    return place(re.sub(r"<fields>.*?</fields>",f"<fields>{fields}</fields>",
                 SORT.replace("<name>SORT_OM_GRAIN</name>","<name>Sort weather reports</name>"),flags=re.S),680)

def dedup():
    return place(re.sub(r"<fields>.*?</fields>","<fields><field><name>Grain</name><case_insensitive>N</case_insensitive></field></fields>",
                 UNIQUE.replace("<name>UNIQUE_OM_GRAIN</name>","<name>Unique weather reports</name>"),flags=re.S),840)

def upsert():
    lookup = "".join(f"<key><name>{field}</name><field>{field}</field><condition>=</condition><name2/></key>" for field in keys)
    values = "".join(f"<value><name>{field}</name><rename>{field}</rename><update>{'N' if field in keys else 'Y'}</update></value>"
                     for field in integers+measures+("ObservationUtc","UpdatedAt"))
    return f"""  <step>
    <name>Insert or update Hourly</name><type>InsertUpdate</type><copies>1</copies><connection>PJICO_DWH</connection>
    <commit>1000</commit><update_bypassed>N</update_bypassed>
    <lookup><schema>core</schema><table>FactWeatherHourly</table>{lookup}{values}</lookup>
    <GUI><xloc>1160</xloc><yloc>144</yloc><draw>Y</draw></GUI>
  </step>"""

def text_input(name, upstream):
    return f"""  <step>
    <name>{name}</name><type>TextFileInput</type><copies>1</copies>
    <accept_filenames>Y</accept_filenames><passing_through_fields>Y</passing_through_fields>
    <accept_field>filename</accept_field><accept_stepname>{upstream}</accept_stepname>
    <separator>|^|</separator><enclosure/><escapechar/><header>N</header><footer>N</footer>
    <noempty>N</noempty><format>mixed</format><encoding>UTF-8</encoding>
    <file><type>CSV</type><compression>None</compression></file>
    <fields><field><name>CsvLine</name><type>String</type><position>-1</position><length>-1</length>
      <precision>-1</precision><trim_type>none</trim_type><repeat>N</repeat></field></fields>
    <limit>0</limit><GUI><xloc>470</xloc><yloc>230</yloc><draw>Y</draw></GUI>
  </step>"""

def xml_input():
    fields="".join(f"""      <field><name>xml_{name}</name><xpath>*[local-name()='{name}']</xpath>
        <element_type>node</element_type><result_type>valueof</result_type><type>String</type>
        <length>-1</length><precision>-1</precision><trim_type>both</trim_type><repeat>N</repeat></field>
""" for name in ("observation_time","station_id","raw_text","temp_c","dewpoint_c","precip_in","wind_speed_kt"))
    return f"""  <step>
    <name>Get data from AWC XML</name><type>getXMLData</type><copies>1</copies>
    <include>N</include><rownum>N</rownum><addresultfile>N</addresultfile>
    <namespaceaware>N</namespaceaware><ignorecomments>Y</ignorecomments><readurl>N</readurl>
    <validating>N</validating><usetoken>N</usetoken><IsIgnoreEmptyFile>N</IsIgnoreEmptyFile>
    <doNotFailIfNoFile>N</doNotFailIfNoFile><encoding>UTF-8</encoding><limit>0</limit>
    <file><name/><filemask/><exclude_filemask/><file_required>N</file_required><include_subfolders/></file>
    <fields>{fields}</fields>
    <loopxpath>//*[local-name()='METAR']</loopxpath><IsInFields>Y</IsInFields><IsAFile>N</IsAFile>
    <XmlField>XmlPayload</XmlField><prunePath/>
    <GUI><xloc>495</xloc><yloc>54</yloc><draw>Y</draw></GUI>
  </step>"""

def source_gate():
    return """  <step>
    <name>Choose METAR input format</name><type>FilterRows</type><copies>1</copies>
    <send_true_to>Unwrap staged AWC XML</send_true_to><send_false_to>Read IEM CSV lines</send_false_to>
    <compare><condition><negated>N</negated><leftvalue>Feed</leftvalue><function>=</function><rightvalue/>
      <value><name>constant</name><type>String</type><text>AWC</text><length>-1</length><precision>-1</precision><isnull>N</isnull></value>
    </condition></compare>
    <GUI><xloc>410</xloc><yloc>144</yloc><draw>Y</draw></GUI>
  </step>"""

def database_lookup(template, name, replacements, x):
    source=re.search(r"  <step>\s*<name>"+template+r"</name>.*?</step>",OM,re.S)[0]
    source=source.replace(f"<name>{template}</name>",f"<name>{name}</name>")
    for old,new in replacements:
        source=source.replace(old,new)
    return place(source,x)

def finalize_nodes(mode):
    path=HERE.parent.parent/"PJICO_DWH"/"sql"/("29_pentaho_np_load.sql" if mode=="NP" else "30_pentaho_metar_load.sql")
    final_sql=path.read_text(encoding="utf-8").split("-- PENTAHO_FINALIZE",1)[1]
    final_sql="""SET NOCOUNT ON;
IF EXISTS (SELECT 1 FROM #NativeRun WHERE LoadRequired=0)
BEGIN
    UPDATE b SET Status='SUCCESS',EndedAt=SYSUTCDATETIME()
    FROM etl.BatchLog b JOIN #NativeRun r ON r.BatchId=b.BatchId;
    RETURN;
END;
"""+final_sql
    return ["""  <step>
    <name>Route Hourly changes and batch completion</name><type>FilterRows</type><copies>1</copies>
    <send_true_to>Wait for Hourly Insert/Update</send_true_to><send_false_to>Lookup or insert DimDataFlag</send_false_to>
    <compare><condition><negated>N</negated><leftvalue>FinalizeOnly</leftvalue><function>=</function><rightvalue/>
       <value><name>constant</name><type>Integer</type><text>1</text><length>-1</length><precision>0</precision><isnull>N</isnull></value>
    </condition></compare>
    <GUI><xloc>1410</xloc><yloc>144</yloc><draw>Y</draw></GUI>
  </step>""", """  <step>
    <name>Wait for Hourly Insert/Update</name><type>BlockUntilStepsFinish</type><copies>1</copies>
    <steps><step><name>Insert or update Hourly</name><CopyNr>0</CopyNr></step></steps>
    <GUI><xloc>1490</xloc><yloc>300</yloc><draw>Y</draw></GUI>
  </step>""", f"""  <step>
    <name>Recalculate Daily and advance Watermark</name><type>ExecSQL</type><copies>1</copies><connection>PJICO_DWH</connection>
    <execute_each_row>Y</execute_each_row><single_statement>Y</single_statement>
    <replace_variables>N</replace_variables><quoteString>N</quoteString><set_params>N</set_params>
    <sql>{escape(final_sql)}</sql><arguments/>
    <GUI><xloc>1730</xloc><yloc>300</yloc><draw>Y</draw></GUI>
  </step>"""]

def project_reader(mode, xml=False):
    source=(HERE/"NormalizeWeather.java.inc").read_text(encoding="utf-8")
    source=source.replace('getVariable("METAR_FEED","NP").toUpperCase(Locale.ROOT)',
                          '"NP"' if mode=="NP" else 'getVariable("METAR_FEED","AWC").toUpperCase(Locale.ROOT)')
    return source.replace("private final boolean xmlInput=false;","private final boolean xmlInput=true;") if xml else source

for mode, name in [("NP","T_LOAD_NP_HOURLY"),("METAR","T_LOAD_METAR")]:
    out=TRANSFORMATIONS / (name+".ktr")
    previous=out.read_text(encoding="utf-8")
    info=re.search(r"  <info>.*?</info>",previous,re.S)[0]
    if "<unique_connections>" not in info:
        info=info.replace("</info>","  <unique_connections>Y</unique_connections>\n  </info>")
    connection=CONNECTION.replace("<database>PJICO_DWH</database>","<database>$"+"{"+mode+"_DATABASE}</database>")
    nodes=[]
    for index,stage in enumerate(stages[:3]):
        temp=re.search(r"  <step>\s*<name>"+stage+r"</name>.*?</step>",previous,re.S)[0]
        if stage=="Build staging file path":
            temp=temp.replace("|| !input.isFile())","|| !input.isFile() || input.length() == 0)")
        nodes.append(place(temp,72+index*100))
    prepare=(HERE/"PrepareWeather.java.inc").read_text(encoding="utf-8")
    if mode=="NP":
        prepare=prepare.replace('getVariable("METAR_FEED","NP").toUpperCase(Locale.ROOT)','"NP"')
        nodes.append(text_input("Read NASA POWER CSV lines",stages[2]))
        nodes.append(java_step("Normalize NP and flag invalid rows",project_reader(mode),weather_types,570))
        routes=[(stages[2],"Read NASA POWER CSV lines"),
                ("Read NASA POWER CSV lines","Normalize NP and flag invalid rows"),
                ("Normalize NP and flag invalid rows",stages[4])]
    else:
        prepare=prepare.replace('getVariable("METAR_FEED","NP").toUpperCase(Locale.ROOT)',
                                'getVariable("METAR_FEED","AWC").toUpperCase(Locale.ROOT)')
        nodes.extend([source_gate(),text_input("Read IEM CSV lines","Choose METAR input format"),
                      place(java_step("Normalize IEM and flag invalid rows",project_reader(mode),weather_types,590),590,230),
                      place(java_step("Unwrap staged AWC XML",(HERE/"UnwrapAwc.java.inc").read_text(encoding="utf-8"),
                                      (("XmlPayload","String"),("XmlInputPath","String"),("XmlInputHash","String")),425),425,54),
                      xml_input(),
                      place(java_step("Normalize AWC and flag invalid rows",project_reader(mode,True),weather_types,590),590,54)])
        routes=[(stages[2],"Choose METAR input format"),("Choose METAR input format","Read IEM CSV lines"),
                ("Choose METAR input format","Unwrap staged AWC XML"),("Unwrap staged AWC XML","Get data from AWC XML"),
                ("Get data from AWC XML","Normalize AWC and flag invalid rows"),
                ("Read IEM CSV lines","Normalize IEM and flag invalid rows"),("Normalize IEM and flag invalid rows",stages[4]),
                ("Normalize AWC and flag invalid rows",stages[4])]
    nodes.append(database_lookup("DB_LOOKUP_SOURCE","Lookup DimSource",
        [("<name>SourceCode</name>","<name>FactSourceCode</name>"),("<rename>SourceKey</rename>","<rename>LookupSourceKey</rename>"),
         ("<cache>N</cache>","<cache>Y</cache>"),("<cache_size>0</cache_size>","<cache_size>4</cache_size>")],1000))
    nodes.append(database_lookup("DIMFLAG_LOOKUP_UPDATE","Lookup or insert DimDataFlag",
        [("<preloadCache>Y</preloadCache>","<preloadCache>N</preloadCache>")],1530))
    if mode=="NP":
        nodes.append(database_lookup("DB_LOOKUP_LOCATION","Lookup effective DimLocation",
            [("<name>LocationCode</name>","<name>LookupLocationCode</name>"),
             ("<name>ObservationDateVN</name>","<name>LookupLocationDate</name>"),
             ("<rename>LocationKey</rename>","<rename>ResolvedLocationKey</rename>")],1130))
    nodes.append(java_step(stages[6],prepare,tuple((key,"Integer") for key in integers if key!="DataFlagKey")
         +tuple((key,"BigNumber") for key in measures)+(("ObservationUtc","Timestamp"),("UpdatedAt","Timestamp"),
          ("ChannelName","String"),("MessageType","String"),("CompletenessLevel","String"),("FinalizeOnly","Integer")),1260))
    nodes.extend([sorting(),dedup(),upsert()])
    nodes[-1]=place(nodes[-1],1700)
    nodes.extend(finalize_nodes(mode))
    tail=[stages[4],stages[5],"Lookup DimSource"]
    if mode=="NP":
        tail.append("Lookup effective DimLocation")
    tail.extend([stages[6],"Route Hourly changes and batch completion","Lookup or insert DimDataFlag",stages[7]])
    routes=(list(zip(stages[:2],stages[1:3]))+routes+list(zip(tail,tail[1:]))+
            [("Route Hourly changes and batch completion","Wait for Hourly Insert/Update"),
             ("Wait for Hourly Insert/Update","Recalculate Daily and advance Watermark")])
    order="".join(f"    <hop><from>{left}</from><to>{right}</to><enabled>Y</enabled></hop>\n" for left,right in routes)
    xml='<?xml version="1.0" encoding="UTF-8"?>\n<transformation>\n'+info+"\n"+connection+"\n  <order>\n"+order+"  </order>\n"+"\n".join(nodes)+"\n</transformation>\n"
    ET.fromstring(xml)
    out.write_text(xml,encoding="utf-8")
