using System.Xml;

namespace Pester
{
    /// <summary>
    /// Writes to another <see cref="XmlWriter"/>, and replaces the characters that XML does not
    /// allow in attribute values, text and CDATA.
    ///
    /// Test names, data, tags and error messages can hold any character, and XmlWriter throws on
    /// the invalid ones, which leaves a cut off report. Doing the replacement here covers every
    /// value the report writers write. WriteAttributeString and WriteElementString are not
    /// overridden because they end up in WriteString.
    /// </summary>
    public sealed class EscapingXmlWriter : XmlWriter
    {
        private readonly XmlWriter _writer;

        public EscapingXmlWriter(XmlWriter writer)
        {
            _writer = writer;
        }

        public override void WriteString(string text) => _writer.WriteString(Formatter.EscapeInvalidXmlChars(text));
        public override void WriteCData(string text) => _writer.WriteCData(Formatter.EscapeInvalidXmlChars(text));
        public override void WriteChars(char[] buffer, int index, int count) => WriteString(new string(buffer, index, count));

        // Everything below is only passed through.
        public override XmlWriterSettings Settings => _writer.Settings;
        public override WriteState WriteState => _writer.WriteState;
        public override void WriteStartDocument() => _writer.WriteStartDocument();
        public override void WriteStartDocument(bool standalone) => _writer.WriteStartDocument(standalone);
        public override void WriteEndDocument() => _writer.WriteEndDocument();
        public override void WriteDocType(string name, string pubid, string sysid, string subset) => _writer.WriteDocType(name, pubid, sysid, subset);
        public override void WriteStartElement(string prefix, string localName, string ns) => _writer.WriteStartElement(prefix, localName, ns);
        public override void WriteEndElement() => _writer.WriteEndElement();
        public override void WriteFullEndElement() => _writer.WriteFullEndElement();
        public override void WriteStartAttribute(string prefix, string localName, string ns) => _writer.WriteStartAttribute(prefix, localName, ns);
        public override void WriteEndAttribute() => _writer.WriteEndAttribute();
        public override void WriteComment(string text) => _writer.WriteComment(text);
        public override void WriteProcessingInstruction(string name, string text) => _writer.WriteProcessingInstruction(name, text);
        public override void WriteEntityRef(string name) => _writer.WriteEntityRef(name);
        public override void WriteCharEntity(char ch) => _writer.WriteCharEntity(ch);
        public override void WriteSurrogateCharEntity(char lowChar, char highChar) => _writer.WriteSurrogateCharEntity(lowChar, highChar);
        public override void WriteWhitespace(string ws) => _writer.WriteWhitespace(ws);
        public override void WriteRaw(char[] buffer, int index, int count) => _writer.WriteRaw(buffer, index, count);
        public override void WriteRaw(string data) => _writer.WriteRaw(data);
        public override void WriteBase64(byte[] buffer, int index, int count) => _writer.WriteBase64(buffer, index, count);
        public override string LookupPrefix(string ns) => _writer.LookupPrefix(ns);
        public override void Flush() => _writer.Flush();
        public override void Close() => _writer.Close();
    }
}
