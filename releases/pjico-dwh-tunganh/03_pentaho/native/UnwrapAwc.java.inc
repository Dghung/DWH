import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.regex.Pattern;

public boolean processRow(StepMetaInterface smi, StepDataInterface sdi) throws KettleException {
    Object[] input=getRow();
    if (input==null) {
        setOutputDone();
        return false;
    }
    String file=get(Fields.In,"filename").getString(input);
    try {
        String xml=new String(Files.readAllBytes(Paths.get(file)),StandardCharsets.UTF_8).strip();
        if (!xml.isEmpty() && xml.charAt(0)==0xfeff) xml=xml.substring(1).strip();
        if (xml.startsWith("\"") && xml.endsWith("\"")) xml=xml.substring(1,xml.length()-1).replace("\"\"","\"");
        if (Pattern.compile("<!\\s*(DOCTYPE|ENTITY)",Pattern.CASE_INSENSITIVE).matcher(xml).find())
            throw new KettleException("DTD and entity declarations are not allowed in METAR XML");
        if (!Pattern.compile("<(?:[\\w.-]+:)?METAR(?:\\s|>)").matcher(xml).find())
            throw new KettleException("AWC XML has no METAR reports");
        Object[] row=new Object[data.outputRowMeta.size()];
        get(Fields.Out,"XmlPayload").setValue(row,xml);
        get(Fields.Out,"XmlInputPath").setValue(row,file);
        get(Fields.Out,"XmlInputHash").setValue(row,get(Fields.In,"FileHash").getString(input));
        putRow(data.outputRowMeta,row);
    } catch (Exception failure) {
        throw new KettleException("Could not prepare staged AWC XML",failure);
    }
    return true;
}
