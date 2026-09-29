#ifndef YUEDU_XPATH_BRIDGE_H
#define YUEDU_XPATH_BRIDGE_H
#include <libxml/HTMLparser.h>
#include <libxml/HTMLtree.h>
#include <libxml/xpath.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    xmlDocPtr document;
    xmlXPathContextPtr context;
    xmlXPathObjectPtr value;
} YDXPath;

static inline void ydXPathFree(YDXPath *handle) {
    if (!handle) return;
    if (handle->value) xmlXPathFreeObject(handle->value);
    if (handle->context) xmlXPathFreeContext(handle->context);
    if (handle->document) xmlFreeDoc(handle->document);
    free(handle);
}
static inline void ydXPathIgnoreError(void *context, xmlErrorPtr error) { (void)context; (void)error; }
static inline xmlNodePtr ydXPathFind(xmlNodePtr node, const char *tag) {
    for (; node; node = node->next) {
        if (node->type == XML_ELEMENT_NODE && strcmp((const char *)node->name, tag) == 0) return node;
        xmlNodePtr child = ydXPathFind(node->children, tag);
        if (child) return child;
    }
    return NULL;
}
static inline int ydXPathAvailable(void) {
#if defined(__APPLE__) && !defined(LIBXML_HAS_XPATH_RESOURCE_LIMITS)
    return 0;
#else
    return 1;
#endif
}
static inline YDXPath *ydXPathCreate(const char *html, int size, const char *expression, const char *tag) {
#if defined(__APPLE__) && !defined(LIBXML_HAS_XPATH_RESOURCE_LIMITS)
    (void)html; (void)size; (void)expression; (void)tag;
    return NULL;
#else
    if (size < 0 || size > 32 * 1024 * 1024 || strlen(expression) > 65536) return NULL;
    YDXPath *handle = (YDXPath *)calloc(1, sizeof(YDXPath));
    if (!handle) return NULL;
    handle->document = htmlReadMemory(html, size, NULL, "UTF-8", HTML_PARSE_NONET | HTML_PARSE_NOERROR | HTML_PARSE_NOWARNING);
    if (!handle->document) { ydXPathFree(handle); return NULL; }
    handle->context = xmlXPathNewContext(handle->document);
    if (!handle->context) { ydXPathFree(handle); return NULL; }
    handle->context->opLimit = 1000000;
    handle->context->error = (xmlStructuredErrorFunc)ydXPathIgnoreError;
    handle->context->node = *tag ? ydXPathFind(xmlDocGetRootElement(handle->document), tag) : (xmlNodePtr)handle->document;
    if (!handle->context->node) { ydXPathFree(handle); return NULL; }
    handle->value = xmlXPathEvalExpression((const xmlChar *)expression, handle->context);
    if (!handle->value || (handle->value->type == XPATH_NODESET && handle->value->nodesetval && handle->value->nodesetval->nodeNr > 10000)) {
        ydXPathFree(handle); return NULL;
    }
    return handle;
#endif
}
static inline int ydXPathCount(YDXPath *handle) {
    if (handle->value->type != XPATH_NODESET) return 1;
    return handle->value->nodesetval ? handle->value->nodesetval->nodeNr : 0;
}
static inline int ydXPathElement(YDXPath *handle, int index) {
    if (index < 0 || index >= ydXPathCount(handle) || handle->value->type != XPATH_NODESET) return 0;
    return handle->value->nodesetval->nodeTab[index]->type == XML_ELEMENT_NODE;
}
static inline char *ydXPathCopy(YDXPath *handle, int index, int markup) {
    if (index < 0 || index >= ydXPathCount(handle)) return NULL;
    xmlChar *text = NULL;
    if (handle->value->type != XPATH_NODESET) text = xmlXPathCastToString(handle->value);
    else {
        xmlNodePtr node = handle->value->nodesetval->nodeTab[index];
        if (node->type == XML_NAMESPACE_DECL) return NULL;
        if (markup && node->type == XML_ELEMENT_NODE) {
            xmlBufferPtr buffer = xmlBufferCreate();
            if (!buffer) return NULL;
            int status = xmlNodeDump(buffer, handle->document, node, 0, 0);
            if (status >= 0 && xmlBufferLength(buffer) <= 8 * 1024 * 1024) text = xmlStrdup(xmlBufferContent(buffer));
            xmlBufferFree(buffer);
        } else text = xmlNodeGetContent(node);
    }
    if (!text) return NULL;
    char *copy = strlen((const char *)text) <= 8 * 1024 * 1024 ? strdup((const char *)text) : NULL;
    xmlFree(text);
    return copy;
}
static inline void ydXPathFreeText(char *text) { free(text); }
#endif
